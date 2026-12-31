-- 1.7.5: the original effects list remains readable by older clients.
alter table avatar_private.map_tokens add column fx175 jsonb not null default '[]', add column fx_requests jsonb not null default '[]';
alter table avatar_private.battles add column previous_turn jsonb;
create function avatar_private.fx_list(t avatar_private.map_tokens) returns jsonb language sql immutable set search_path='' as $$
 select coalesce(jsonb_agg(coalesce((select j from jsonb_array_elements(t.fx175) j where j->>'k'=code limit 1),jsonb_build_object('k',code)) order by pos),'[]')
 from jsonb_array_elements_text(t.effects) with ordinality x(code,pos)
$$;
create function avatar_private.fx_unit(k text,subject text,units jsonb) returns text language sql immutable set search_path='' as $$
 select j->>'id' from jsonb_array_elements(units) j where
 case when k='npc' then j->>'npc_id'=subject else j->>'user_id'=split_part(subject,':',1) end limit 1
$$;
create function avatar_private.fx_name(k text) returns text language sql immutable set search_path='' as $$
 select '{"blinded":"Ослепление","charmed":"Очарование","deafened":"Оглушение (слух)","exhaustion":"Истощение","frightened":"Испуг","grappled":"Захват","incapacitated":"Недееспособность","invisible":"Невидимость","paralyzed":"Паралич","petrified":"Окаменение","poisoned":"Отравление","prone":"Сбит с ног","restrained":"Опутанность","stunned":"Ошеломление","unconscious":"Без сознания"}'::jsonb->>k
$$;
create function avatar_private.fx_clean(f jsonb,src uuid) returns jsonb language plpgsql immutable set search_path='' as $$
declare duration int;dc int;ability text:=nullif(f->>'attr','');
begin
 if avatar_private.fx_name(f->>'k') is null or ability not in ('str','dex','con','int','wis','cha') then raise exception 'INVALID_MAP_EFFECT';end if;
 duration:=(f->>'left')::int;
 if duration not between 1 and 990 then raise exception 'INVALID_MAP_EFFECT';end if;
 if ability is not null then dc:=(f->>'dc')::int;if dc is null or dc not between 1 and 40 then raise exception 'INVALID_MAP_EFFECT';end if;end if;
 return jsonb_strip_nulls(jsonb_build_object('k',f->>'k','src',src,'left',duration,'unit',case when f->>'unit'='min' then 'min' else 'round' end,'attr',ability,'dc',dc));
end $$;
create function avatar_private.fx_tick(xs jsonb) returns jsonb language sql immutable set search_path='' as $$
 select coalesce(jsonb_agg(case when j?'left' then (j-'rolled')||jsonb_build_object('left',(j->>'left')::int-1) else j-'rolled' end order by pos),'[]') from jsonb_array_elements(xs) with ordinality x(j,pos) where coalesce((j->>'left')::int,2)>1
$$;
create function avatar_private.fx_keys(xs jsonb) returns jsonb language sql immutable set search_path='' as $$
 select coalesce(jsonb_agg(j->'k' order by pos),'[]') from jsonb_array_elements(xs) with ordinality x(j,pos)
$$;
revoke all on function avatar_private.fx_list(avatar_private.map_tokens),avatar_private.fx_unit(text,text,jsonb),avatar_private.fx_name(text),avatar_private.fx_clean(jsonb,uuid),avatar_private.fx_tick(jsonb),avatar_private.fx_keys(jsonb) from public,anon,authenticated;
;
CREATE OR REPLACE FUNCTION avatar_private.map_scene_view(cid uuid, sid uuid, me uuid, gm boolean, known_image text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare fb avatar_private.battles%rowtype; m avatar_private.campaign_maps%rowtype; t avatar_private.map_tokens%rowtype; h jsonb; cfg avatar_private.campaign_npcs%rowtype; result jsonb:='[]'; v jsonb; visible boolean; stats jsonb; own boolean; sc avatar_private.map_scenes%rowtype; world jsonb; segments lseg[]; vc integer[]:='{}'; ec integer[]:='{}';
begin
 select * into sc from avatar_private.map_scenes where campaign_id=cid and id=sid;
 if not found then raise exception 'ACCESS_DENIED';end if;
 select * into m from avatar_private.campaign_maps where scene_id=sid;
 world:=avatar_private.lighting_world(sid,me);segments:=avatar_private.lighting_segments(sid,false);
 if sc.dynamic_vision and not gm then
  vc:=avatar_private.lighting_cells(world,segments,sc.fog_enabled,sc.fog);
  -- Keep the current region first, then older cells up to the bounded memory size.
  ec:=vc||array(select oldcell from (select unnest(coalesce((select cells from avatar_private.map_explored where scene_id=sid and user_id=me),'{}')) oldcell except select unnest(vc)) older order by oldcell limit greatest(0,100000-cardinality(vc)));
 end if;
 if sc.active then select * into fb from avatar_private.battles where campaign_id=cid and status='active';end if;
 for t in select * from avatar_private.map_tokens where scene_id=sid order by id loop
  h:=avatar_private.map_subject(cid,t.kind,t.subject);if h is null then continue;end if;
  own:=t.kind='player' and t.subject=me::text or t.kind='companion' and split_part(t.subject,':',1)=me::text;
  if not gm and (t.layer='gm' or (not own and (not avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,t.x,t.y) or not avatar_private.lighting_point(world,segments,t.x,t.y)))) then continue;end if;
  stats:=case when t.kind<>'companion' then avatar_private.battle_npc_stats(h) else h end;
  if t.kind='npc' then
   select * into cfg from avatar_private.campaign_npcs where campaign_id=cid and npc_id=t.subject;
   visible:=coalesce(cfg.visible,false);
   if not gm and not visible then continue;end if;
   v:=jsonb_build_object('name',case when gm or 'name'=any(cfg.fields) then h->>'name' else 'Неизвестный NPC' end,'portrait',case when gm or 'portrait'=any(cfg.fields) then h->>'portrait' else '' end,'hidden',not visible);
  else v:=jsonb_build_object('name',h->>'name','portrait',h->>'portrait','classId',h->>'classId');end if;
  if gm or own or (t.kind='npc' and 'health'=any(cfg.fields)) then v:=v||jsonb_build_object('hp',stats->'hp','maxHp',stats->'maxHp');end if;
  if gm or own or (t.kind='npc' and 'level'=any(cfg.fields)) then v:=v||jsonb_build_object('level',stats->'level');end if;
  if t.kind<>'companion' and (gm or own or (t.kind='npc' and 'resource'=any(cfg.fields))) then v:=v||jsonb_build_object('resource',stats->'resource','maxResource',stats->'maxResource');end if;
  if gm or t.kind<>'npc' or 'conditions'=any(cfg.fields) then v:=v||jsonb_build_object('effects',t.effects,'fx',avatar_private.fx_list(t));end if;
  if gm then v:=v||jsonb_build_object('fxRequests',t.fx_requests);end if;
  if (gm or own) and fb.turn_id<>'' and not fb.paused and avatar_private.fx_unit(t.kind,t.subject,fb.units)=fb.turn_id then v:=v||jsonb_build_object('fxTurn',fb.id,'fxRound',fb.round);end if;
  if gm or own then v:=v||jsonb_build_object('sight_feet',t.sight_feet,'dark_feet',t.dark_feet,'portable_on',t.portable_on,'portable_feet',t.portable_feet,'own',own);end if;

  if ((gm and t.kind='npc' and h->>'recordKind'='detailed') or (not gm and own and t.kind='player' and me=auth.uid()))
    and h->>'classId' in ('water','earth','air','fire','avatar','martial') and jsonb_typeof(h->'resource')='number' then
   v:=v||jsonb_build_object('reserve',avatar_private.reserve_profile(h));
  end if;
  v:=v||jsonb_build_object('sizeRank',avatar_private.size_rank(t,h),'sizeBase',avatar_private.size_base(t.kind,h));
  result:=result||jsonb_build_array(v||jsonb_build_object('id',t.id,'kind',t.kind,'subject',case when gm or t.kind='player' or own then t.subject end,'x',t.x,'y',t.y,'revision',t.revision,'movable',(gm or own) and not t.locked,'locked',t.locked,'layer',t.layer,'route',case when gm or (not sc.fog_enabled and not sc.dynamic_vision) or own then t.route else '[]'::jsonb end,'feet',case when gm or (not sc.fog_enabled and not sc.dynamic_vision) or own then t.feet else 0 end));
 end loop;
 v:=jsonb_build_object('scene_id',sid,'scene_name',sc.name,'active_scene', (select id from avatar_private.map_scenes where campaign_id=cid and active),'scenes',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'active',s.active) order by s.created_at,s.id) from avatar_private.map_scenes s where s.campaign_id=cid and (gm or s.active)),'[]'),'fog_enabled',sc.fog_enabled,'fog',sc.fog,'background_locked',coalesce(m.background_locked,false),'grid',coalesce(m.grid,'square'),'revision',coalesce(m.revision,0),'image_version',case when sid=cid then to_jsonb(coalesce(m.image_version,0)) else to_jsonb(sid::text||':'||coalesce(m.image_version,0)::text) end,'image_x',coalesce(m.image_x,0),'image_y',coalesce(m.image_y,0),'image_w',coalesce(m.image_w,20),'image_h',coalesce(m.image_h,15),'tokens',result,'drawings',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'points',d.points,'color',d.color,'closed',d.closed,'revision',d.revision,'layer',d.layer,'locked',d.locked,'editable',(gm or d.author=me) and not d.locked,'manageable',gm or d.author=me) order by d.created_at,d.id) from avatar_private.map_drawings d where d.scene_id=sid and (gm or (d.layer<>'gm' and not exists(select 1 from jsonb_array_elements(d.points) p where not avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(p->>'x')::numeric,(p->>'y')::numeric) or not avatar_private.lighting_point(world,segments,(p->>'x')::numeric,(p->>'y')::numeric))))),'[]'),'pins',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'description',p.description,'x',p.x,'y',p.y,'visible',p.visible,'revision',p.revision) order by p.id) from avatar_private.map_pins p where p.scene_id=sid and (gm or (p.visible and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,p.x,p.y) and avatar_private.lighting_point(world,segments,p.x,p.y)))),'[]'));
 if known_image is distinct from (case when sid=cid then coalesce(m.image_version,0)::text else sid::text||':'||coalesce(m.image_version,0)::text end) then v:=v||jsonb_build_object('image',coalesce(m.image,''));end if;
 v:=v||jsonb_build_object('dynamic_vision',sc.dynamic_vision,'ambient',sc.ambient,'lighting_revision',sc.lighting_revision,'visible_cells',vc,'explored_cells',ec,'lighting_tints',case when sc.dynamic_vision and not gm then avatar_private.lighting_tints(world,segments,vc) else '[]'::jsonb end,'gm_place_only',sc.dynamic_vision or exists(select 1 from avatar_private.map_barriers mb where mb.scene_id=sid),
 'barriers',coalesce((select jsonb_agg(to_jsonb(b)-'scene_id' order by b.id) from avatar_private.map_barriers b where b.scene_id=sid and (gm or (b.kind='door' and avatar_private.lighting_point(world,avatar_private.lighting_segments_except(sid,b.id),(b.ax+b.bx)/2,(b.ay+b.by)/2) and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(b.ax+b.bx)/2,(b.ay+b.by)/2)))),'[]'),
 'collision_edges',case
 when gm then '[]'::jsonb
 when not sc.dynamic_vision and not sc.fog_enabled then
 coalesce((select jsonb_agg(jsonb_build_object('kind',z.kind,'ax',z.ax,'ay',z.ay,'bx',z.bx,'by',z.by)) from avatar_private.map_barriers z where z.scene_id=sid and z.kind<>'door'),'[]')
 else
 -- Only send short pieces bordering visible half-cells. Never include hidden IDs or locks.
 coalesce((with edges as (
  select z.*,z.bx-z.ax dx,z.by-z.ay dy,ceil(2*sqrt((z.bx-z.ax)^2+(z.by-z.ay)^2))::int n
  from avatar_private.map_barriers z where z.scene_id=sid and (z.kind<>'door' or not z.opened)
 ), spans as (
  select distinct z.id,z.kind,z.ax,z.ay,z.dx,z.dy,z.n,j from edges z
  cross join lateral (select ((i->>'x')::numeric-z.ax)*z.dx+((i->>'y')::numeric-z.ay)*z.dy proj,(i->>'vision')::numeric+1 radius from jsonb_array_elements(world->'viewers') i) r
  cross join lateral generate_series(greatest(0,floor(r.proj*z.n/(z.dx^2+z.dy^2)-r.radius*2-2)::int),least(z.n-1,ceil(r.proj*z.n/(z.dx^2+z.dy^2)+r.radius*2+2)::int)) j
  where exists(select 1 from (values(-.26,0),(.26,0),(0,.26),(0,-.26)) offx(x,y)
   cross join lateral (select z.ax+z.dx*(j+.5)/z.n+offx.x px,z.ay+z.dy*(j+.5)/z.n+offx.y py) sample
   where case when sc.dynamic_vision then avatar_private.lighting_cell(px,py)=any(vc) else avatar_private.map_fog_visible(true,sc.fog,px,py) end)
 ) select jsonb_agg(jsonb_build_object('kind',case when kind='window' then 'window' else 'wall' end,'ax',ax+dx*j/n,'ay',ay+dy*j/n,'bx',ax+dx*(j+1)/n,'by',ay+dy*(j+1)/n)) from spans),'[]') end,
 'structures',coalesce((
 select jsonb_agg(jsonb_build_object('id',bs.id,'cells',vis.parts,'manage',gm or bs.owner_id=me,'own',bs.owner_id=me,'element',bs.data->>'element','type',bs.data->>'type') ||
 case when gm or bs.owner_id=me then bs.data||jsonb_build_object('hero',bs.hero_id,'keep',bs.upkeep,'paid',bs.paid) else '{}' end order by bs.created_at)
 from avatar_private.map_structures bs
 cross join lateral (select jsonb_agg(cell order by ord) parts from jsonb_array_elements(bs.cells) with ordinality it(cell,ord)
 where gm or (avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(cell->>'x')::numeric,(cell->>'y')::numeric)
 and (not sc.dynamic_vision or avatar_private.lighting_cell((cell->>'x')::numeric,(cell->>'y')::numeric)=any(vc)))) vis
 where bs.scene_id=sid and (gm or not bs.hidden) and vis.parts is not null),'[]'),
 'lights',case when gm then coalesce((select jsonb_agg(to_jsonb(l)-'scene_id' order by l.id) from avatar_private.map_lights l where l.scene_id=sid),'[]') when not sc.dynamic_vision then
 coalesce((select jsonb_agg(jsonb_build_object('x',l.x,'y',l.y,'radius_feet',l.radius_feet,'brightness',l.brightness,'color',l.color,'enabled',true)) from avatar_private.map_lights l where l.scene_id=sid and l.enabled and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,l.x,l.y)),'[]') else '[]'::jsonb end);
 if not gm then
  select coalesce(jsonb_agg(case when j?'fx' then jsonb_set(j,'{fx}',(select coalesce(jsonb_agg(case when f?'src' and not exists(select from jsonb_array_elements(result) src where src->>'id'=f->>'src') then (f-'src')||'{"unknown":true}' else f end),'[]') from jsonb_array_elements(j->'fx') f)) else j end),'[]') into result from jsonb_array_elements(result) j;
  v:=jsonb_set(v,'{tokens}',result);
 end if;
 return v;
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.map_action(cid uuid, me uuid, gm boolean, archived boolean, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare fb avatar_private.battles%rowtype;fl jsonb;fo jsonb;fr jsonb;fn175 jsonb;fh jsonb;fk text;fname text;src175 uuid;bonus175 int;die175 int;size_h jsonb; size_b int; size_i int; size_r float8; frac_lo numeric; frac_hi numeric; frac_mid numeric; clipped jsonb; m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text; d avatar_private.map_drawings%rowtype; sid uuid; sc avatar_private.map_scenes%rowtype; pin avatar_private.map_pins%rowtype; nm text; ly text; rect jsonb; snapshot jsonb; barrier avatar_private.map_barriers%rowtype; delta_x numeric; delta_y numeric; end_y numeric; len2 numeric; u1 numeric; u2 numeric; light avatar_private.map_lights%rowtype; segs lseg[]; prevx numeric; prevy numeric; rr numeric; br numeric; a numeric; b numeric; c numeric; e numeric;
begin
 insert into avatar_private.map_scenes(id,campaign_id,name,active) select cid,cid,'Основная карта',true where not exists(select 1 from avatar_private.map_scenes where campaign_id=cid) on conflict do nothing;
 select id into sid from avatar_private.map_scenes where campaign_id=cid and active;
 -- Use precisely the same projection as the chosen approved player, always on their active scene.
 if args?'preview_user' then
  if not gm or action<>'map_view' then raise exception 'ACCESS_DENIED';end if;
  if not exists(select 1 from avatar_private.members pm where pm.campaign_id=cid and pm.status='approved' and pm.user_id::text=args->>'preview_user' and pm.user_id<>me) then raise exception 'ACCESS_DENIED';end if;
  return avatar_private.map_scene_view(cid,sid,(args->>'preview_user')::uuid,false,args->>'image_version');
 end if;
 if gm and args?'scene_id' then sid:=(args->>'scene_id')::uuid;end if;
 select * into sc from avatar_private.map_scenes where campaign_id=cid and id=sid;
 if not found then raise exception 'ACCESS_DENIED';end if;
 if action='map_view' then snapshot:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');if not gm and not archived then perform avatar_private.lighting_remember(sid,me,snapshot);end if;return snapshot;end if;

 if action='map_reserve_log' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  return coalesce((select jsonb_agg(ev.report order by ev.id desc) from avatar_private.reserve_events ev where ev.scene_id=sid),'[]'::jsonb);
 end if;
 if archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if not gm and args?'scene_id' and args->>'scene_id'<>sid::text then raise exception 'MAP_CONFLICT';end if;

 if action in ('map_fx_set','map_fx_remove','map_fx_save','map_fx_accept','map_fx_deny') then
  select * into fb from avatar_private.battles where campaign_id=cid and status='active' for update;
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or (not gm and (action<>'map_fx_save' or t.layer='gm' or t.kind not in ('player','companion') or split_part(t.subject,':',1)<>me::text)) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  fl:=avatar_private.fx_list(t);fk:=args->>'key';fr:=t.fx_requests;
  if avatar_private.fx_name(fk) is null then raise exception 'INVALID_MAP_EFFECT';end if;
  select j into fo from jsonb_array_elements(fl) j where j->>'k'=fk;
  select coalesce(jsonb_agg(j),'[]') into fl from jsonb_array_elements(fl) j where j->>'k'<>fk;
  fname:=coalesce(avatar_private.map_subject(cid,t.kind,t.subject)->>'name','Фишка')||' · '||avatar_private.fx_name(fk);
  if action='map_fx_save' then
   if fb.turn_id is null or fb.turn_id='' or fb.paused or avatar_private.fx_unit(t.kind,t.subject,fb.units) is distinct from fb.turn_id or not coalesce(fo?'attr',false) or fo?'rolled' or not sc.active then raise exception 'MAP_CONFLICT';end if;
   if fb.id::text is distinct from args->>'battle' or fb.round is distinct from (args->>'round')::int then raise exception 'MAP_CONFLICT';end if;
   fh:=avatar_private.map_subject(cid,t.kind,t.subject);
   bonus175:=floor((avatar_private.battle_int(fh->'stats'->(fo->>'attr'),10,1,30)-10)/2.0);
   die175:=1+floor(random()*20);
   fname:=fname||' · к20 ('||die175||') '||case when bonus175>=0 then '+' else '' end||bonus175||' = '||(die175+bonus175)||' · Сл '||(fo->>'dc');
   if die175+bonus175>=(fo->>'dc')::int then fname:=fname||' · снято';
   else fl:=fl||jsonb_build_array(fo||'{"rolled":true}');fname:=fname||' · эффект остаётся';end if;
  elsif action='map_fx_remove' then fname:=fname||' · снято';
  else
   if action='map_fx_set' then
    src175:=(args#>>'{fx,src}')::uuid;
    if src175 is not null and not exists(select from avatar_private.map_tokens where id=src175 and scene_id=sid) then raise exception 'INVALID_MAP_EFFECT';end if;
    fn175:=avatar_private.fx_clean(args->'fx',src175);
    if fn175->>'k' is distinct from fk then raise exception 'INVALID_MAP_EFFECT';end if;
   else
    select j into fn175 from jsonb_array_elements(fr) j where j->>'k'=fk and j->>'src'=args->>'src';
    if not found then raise exception 'MAP_CONFLICT';end if;
    select coalesce(jsonb_agg(j),'[]') into fr from jsonb_array_elements(fr) j where j<>fn175;
    if action='map_fx_deny' then
     update avatar_private.map_tokens set fx_requests=fr,revision=revision+1 where id=t.id;
     perform avatar_private.combat_signal(cid);return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
    end if;
   end if;
   if fo?'rolled' then fn175:=fn175||'{"rolled":true}';end if;
   fl:=fl||jsonb_build_array(fn175);fname:=fname||' · '||coalesce((fn175->>'left')||' раунд.','до снятия');
  end if;
  update avatar_private.map_tokens set fx175=fl,effects=avatar_private.fx_keys(fl),fx_requests=fr,revision=revision+1 where id=t.id;
  if fb.id is not null then
   update avatar_private.battles set log=jsonb_build_array(left(fname,320))||(fb.log-199),revision=revision+1,previous_turn=null where id=fb.id;
  end if;
  perform avatar_private.combat_signal(cid);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version')||jsonb_build_object('fxMessage',left(fname,320));
 end if;
 if action='map_size' then
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or (not gm and (t.layer='gm' or t.locked or not ((t.kind='player' and t.subject=me::text) or (t.kind='companion' and split_part(t.subject,':',1)=me::text)))) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  size_h:=avatar_private.map_subject(cid,t.kind,t.subject);
  size_b:=avatar_private.size_base(t.kind,size_h);
  if size_h is null or (args->>'base')::int is distinct from size_b then raise exception 'MAP_CONFLICT';end if;
  if jsonb_typeof(args->'rank') is distinct from 'number' or (args->>'rank') !~ '^[0-5]$' then raise exception 'INVALID_MAP_TOKEN';end if;
  size_i:=(args->>'rank')::int;
  if not gm and abs(size_i-size_b)>1 then raise exception 'ACCESS_DENIED';end if;
  size_r:=.4*avatar_private.size_width(size_i);
  if size_i>avatar_private.size_rank(t,size_h) and exists(select from unnest(avatar_private.lighting_segments(sid,true)) edge where (point(t.x::float8,t.y::float8) <-> edge)+.00009<size_r) then raise exception 'MAP_SIZE_BLOCKED';end if;
  update avatar_private.map_tokens set size_override=case when size_i<>size_b then size_i end,size_source=case when size_i<>size_b then avatar_private.size_source(t.kind,size_h) end,revision=revision+1 where id=t.id;
  perform avatar_private.combat_signal(cid);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 elsif action='map_structure_remove' then
  delete from avatar_private.map_structures where scene_id=sid and id=(args->>'structure_id')::uuid and (gm or owner_id=me);
  if not found then raise exception 'ACCESS_DENIED';end if;
  perform avatar_private.combat_signal(cid);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_reserve' then
  perform avatar_private.use_reserve(cid,sid,me,gm,args);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_lighting_settings' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if args->>'ambient' not in ('day','dusk','night') or args->>'ambient' is null then raise exception 'INVALID_LIGHT';end if;
  if (args->>'revision')::bigint is distinct from sc.lighting_revision then raise exception 'MAP_CONFLICT';end if;
  update avatar_private.map_scenes set dynamic_vision=coalesce(args->'enabled'='true',false),ambient=args->>'ambient',lighting_revision=lighting_revision+1 where id=sid;
 elsif action='map_barrier_save' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  k:=args->>'kind';if k not in ('wall','door','window') or k is null then raise exception 'INVALID_BARRIER';end if;
  a:=avatar_private.map_coord(args->'ax',-4999,4999);b:=avatar_private.map_coord(args->'ay',-4999,4999);c:=avatar_private.map_coord(args->'bx',-4999,4999);e:=avatar_private.map_coord(args->'by',-4999,4999);
  if (a-c)^2+(b-e)^2<.0025 then raise exception 'INVALID_BARRIER';end if;
  if args?'barrier_id' then
   update avatar_private.map_barriers set kind=k,ax=a,ay=b,bx=c,by=e,opened=k='door' and coalesce(args->'opened'='true',false) and not coalesce(args->'locked'='true',false),locked=k='door' and coalesce(args->'locked'='true',false),revision=revision+1 where id=(args->>'barrier_id')::uuid and scene_id=sid and revision=(args->>'revision')::bigint;
   if not found then raise exception 'MAP_CONFLICT';end if;
  else
   -- Cut a single wall atomically, with optimistic concurrency and server-side projection.
   if args?'wall_id' then
    if k not in ('window','door') then raise exception 'INVALID_BARRIER';end if;
    select * into barrier from avatar_private.map_barriers where scene_id=sid and id=(args->>'wall_id')::uuid and kind='wall' and revision=(args->>'wall_revision')::bigint for update;
    if not found then raise exception 'MAP_CONFLICT';end if;
    select db.by into end_y from avatar_private.map_barriers db where db.id=barrier.id;
    delta_x:=barrier.bx-barrier.ax;delta_y:=end_y-barrier.ay;len2:=delta_x^2+delta_y^2;
    u1:=((a-barrier.ax)*delta_x+(b-barrier.ay)*delta_y)/len2;
    u2:=((c-barrier.ax)*delta_x+(e-barrier.ay)*delta_y)/len2;
    if abs((a-barrier.ax)*delta_y-(b-barrier.ay)*delta_x)>.01*sqrt(len2)
      or abs((c-barrier.ax)*delta_y-(e-barrier.ay)*delta_x)>.01*sqrt(len2)
      or least(u1,u2)<-.00001 or greatest(u1,u2)>1.00001 then raise exception 'INVALID_BARRIER';end if;
    if u1>u2 then br:=u1;u1:=u2;u2:=br;end if;
    if u1*sqrt(len2)<.05 then u1:=0;end if;
    if (1-u2)*sqrt(len2)<.05 then u2:=1;end if;
    a:=barrier.ax+delta_x*u1;b:=barrier.ay+delta_y*u1;c:=barrier.ax+delta_x*u2;e:=barrier.ay+delta_y*u2;
    if (a-c)^2+(b-e)^2<.00249999 then raise exception 'INVALID_BARRIER';end if;
    delete from avatar_private.map_barriers where id=barrier.id;
    if u1>0 then insert into avatar_private.map_barriers(scene_id,kind,ax,ay,bx,by) values(sid,'wall',barrier.ax,barrier.ay,a,b);end if;
    if u2<1 then insert into avatar_private.map_barriers(scene_id,kind,ax,ay,bx,by) values(sid,'wall',c,e,barrier.bx,end_y);end if;
   end if;
   if (select count(*) from avatar_private.map_barriers where scene_id=sid)>=200 then raise exception 'MAP_LIMIT';end if;
   insert into avatar_private.map_barriers(scene_id,kind,ax,ay,bx,by) values(sid,k,a,b,c,e);
  end if;
 elsif action='map_barrier_delete' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  delete from avatar_private.map_barriers where scene_id=sid and id=(args->>'barrier_id')::uuid and revision=(args->>'revision')::bigint;if not found then raise exception 'MAP_CONFLICT';end if;
 elsif action='map_door_toggle' then
  select * into barrier from avatar_private.map_barriers where scene_id=sid and id=(args->>'barrier_id')::uuid and kind='door' for update;
  if not found then raise exception 'ACCESS_DENIED';end if;
  if barrier.locked then raise exception 'DOOR_LOCKED';end if;
  select db.ax,db.ay,db.bx,db.by into a,b,c,e from avatar_private.map_barriers db where db.id=barrier.id;
  if not gm and not exists(select 1 from avatar_private.map_tokens dt where dt.scene_id=sid and dt.kind='player' and dt.subject=me::text and dt.layer='actors' and (point(dt.x::float8,dt.y::float8) <-> lseg(point(a::float8,b::float8),point(c::float8,e::float8)))<=1.5 and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(a+c)/2,(b+e)/2) and avatar_private.lighting_point(avatar_private.lighting_world(sid,me),avatar_private.lighting_segments_except(sid,barrier.id),(a+c)/2,(b+e)/2)) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from barrier.revision then raise exception 'MAP_CONFLICT';end if;
  update avatar_private.map_barriers set opened=not opened,revision=revision+1 where id=barrier.id;
 elsif action='map_light_save' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  xx:=avatar_private.map_coord(args->'x',-4999,4999);yy:=avatar_private.map_coord(args->'y',-4999,4999);rr:=avatar_private.map_coord(args->'radius_feet',5,150);br:=avatar_private.map_coord(args->'brightness',0,1);col:=args->>'color';
  if col is null or col !~ '^#[0-9a-fA-F]{6}$' then raise exception 'INVALID_LIGHT';end if;
  if args?'light_id' then
   update avatar_private.map_lights set x=xx,y=yy,radius_feet=rr,brightness=br,color=col,enabled=coalesce(args->'enabled'='true',false),revision=revision+1 where id=(args->>'light_id')::uuid and scene_id=sid and revision=(args->>'revision')::bigint;if not found then raise exception 'MAP_CONFLICT';end if;
  else
   if (select count(*) from avatar_private.map_lights where scene_id=sid)>=50 then raise exception 'MAP_LIMIT';end if;
   insert into avatar_private.map_lights(scene_id,x,y,radius_feet,brightness,color,enabled) values(sid,xx,yy,rr,br,col,coalesce(args->'enabled'='true',false));
  end if;
 elsif action='map_light_delete' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  delete from avatar_private.map_lights where scene_id=sid and id=(args->>'light_id')::uuid and revision=(args->>'revision')::bigint;if not found then raise exception 'MAP_CONFLICT';end if;
 elsif action in ('map_portable_light','map_sight') then
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or (not gm and (action='map_sight' or t.layer='gm' or t.kind<>'player' or t.subject<>me::text)) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  if action='map_sight' then update avatar_private.map_tokens set sight_feet=avatar_private.map_coord(args->'sight_feet',5,150),dark_feet=avatar_private.map_coord(args->'dark_feet',0,150),revision=revision+1 where id=t.id;
  else update avatar_private.map_tokens set portable_on=coalesce(args->'enabled'='true',false),portable_feet=avatar_private.map_coord(args->'radius_feet',5,150),revision=revision+1 where id=t.id;end if;
 elsif action='map_exploration_reset' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  delete from avatar_private.map_explored where scene_id=sid;
 elsif action in ('map_scene_create','map_scene_rename','map_scene_activate','map_fog_reset','map_fog_patch','map_fog_toggle','map_token_layer','map_drawing_layer','map_background_lock','map_pin_save','map_pin_delete') then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if action='map_scene_create' then
   nm:=left(trim(coalesce(args->>'name','')),100);if nm='' or (select count(*) from avatar_private.map_scenes where campaign_id=cid)>=50 then raise exception 'MAP_LIMIT';end if;
   insert into avatar_private.map_scenes(campaign_id,name) values(cid,nm) returning id into sid;
  elsif action='map_scene_rename' then
   nm:=left(trim(coalesce(args->>'name','')),100);if nm='' then raise exception 'INVALID_MAP_NAME';end if;
   update avatar_private.map_scenes set name=nm where id=sid;
  elsif action='map_scene_activate' then
   update avatar_private.map_scenes set active=false where campaign_id=cid and active;
   update avatar_private.map_scenes set active=true where id=sid;
  elsif action='map_fog_reset' then update avatar_private.map_scenes set fog='[]',fog_enabled=true where id=sid;
  elsif action='map_fog_toggle' then update avatar_private.map_scenes set fog_enabled=coalesce(args->'enabled'='true',false) where id=sid;
  elsif action='map_fog_patch' then
   if jsonb_array_length(sc.fog)>=300 then raise exception 'MAP_LIMIT';end if;
   a:=avatar_private.map_coord(args->'l',-5000,5000);b:=avatar_private.map_coord(args->'r',-5000,5000);c:=avatar_private.map_coord(args->'t',-5000,5000);e:=avatar_private.map_coord(args->'b',-5000,5000);
   if a>=b or c>=e then raise exception 'INVALID_DRAWING';end if;
   rect:=jsonb_build_object('l',a,'r',b,'t',c,'b',e,'reveal',coalesce(args->'reveal'='true',false));
   update avatar_private.map_scenes set fog_enabled=true,fog=fog||jsonb_build_array(rect) where id=sid;
  elsif action='map_background_lock' then
   insert into avatar_private.campaign_maps(campaign_id,scene_id) values(cid,sid) on conflict do nothing;
   update avatar_private.campaign_maps set background_locked=coalesce(args->'locked'='true',false),revision=revision+1 where scene_id=sid;
  elsif action='map_token_layer' then
   ly:=args->>'layer';if ly not in ('actors','gm') or ly is null then raise exception 'INVALID_MAP_TOKEN';end if;
   select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
   if not found then raise exception 'ACCESS_DENIED';end if;
   if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
   update avatar_private.map_tokens set layer=ly,locked=coalesce(args->'locked'='true',false),revision=revision+1 where id=t.id;
  elsif action='map_drawing_layer' then
   ly:=args->>'layer';if ly not in ('drawing','decoration','gm') or ly is null then raise exception 'INVALID_DRAWING';end if;
   select * into d from avatar_private.map_drawings where scene_id=sid and id=(args->>'drawing_id')::uuid for update;
   if not found then raise exception 'ACCESS_DENIED';end if;
   if (args->>'revision')::bigint is distinct from d.revision then raise exception 'MAP_CONFLICT';end if;
   update avatar_private.map_drawings set layer=ly,locked=coalesce(args->'locked'='true',false),revision=revision+1 where id=d.id;
  elsif action='map_pin_save' then
   nm:=left(trim(coalesce(args->>'name','')),100);if nm='' then raise exception 'INVALID_MAP_NAME';end if;
   xx:=avatar_private.map_coord(args->'x',-5000,5000);yy:=avatar_private.map_coord(args->'y',-5000,5000);
   if args?'pin_id' then
    select * into pin from avatar_private.map_pins where scene_id=sid and id=(args->>'pin_id')::uuid for update;
    if not found then raise exception 'ACCESS_DENIED';end if;
    if (args->>'revision')::bigint is distinct from pin.revision then raise exception 'MAP_CONFLICT';end if;
    update avatar_private.map_pins set name=nm,description=left(coalesce(args->>'description',''),10000),x=xx,y=yy,visible=coalesce(args->'visible'='true',false),revision=revision+1 where id=pin.id;
   else
    if (select count(*) from avatar_private.map_pins where scene_id=sid)>=200 then raise exception 'MAP_LIMIT';end if;
    insert into avatar_private.map_pins(campaign_id,scene_id,name,description,x,y,visible) values(cid,sid,nm,left(coalesce(args->>'description',''),10000),xx,yy,coalesce(args->'visible'='true',false));
   end if;
  elsif action='map_pin_delete' then
   delete from avatar_private.map_pins where scene_id=sid and id=(args->>'pin_id')::uuid and revision=(args->>'revision')::bigint;
   if not found then raise exception 'MAP_CONFLICT';end if;
  end if;
 elsif action='map_place' then
  if not gm and (sc.dynamic_vision or exists(select 1 from avatar_private.map_barriers mb where mb.scene_id=sid)) then raise exception 'MAP_GM_PLACE';end if;
  k:=coalesce(args->>'kind','player');s:=args->>'subject';
  if not gm and not ((k='player' and s=me::text) or (k='companion' and split_part(s,':',1)=me::text)) then raise exception 'ACCESS_DENIED';end if;
  if k not in ('player','npc','companion') or s is null or avatar_private.map_subject(cid,k,s) is null then raise exception 'INVALID_MAP_TOKEN';end if;
  xx:=avatar_private.map_coord(args->'x',-5000,5000);yy:=avatar_private.map_coord(args->'y',-5000,5000);
  if (select count(*) from avatar_private.map_tokens where scene_id=sid)>=200 then raise exception 'MAP_LIMIT';end if;
  insert into avatar_private.map_tokens(campaign_id,scene_id,kind,subject,x,y) values(cid,sid,k,s,xx,yy)
  on conflict(scene_id,kind,subject) do nothing;
 elsif action in ('map_move','map_remove') then
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or t.locked or (not gm and (t.layer='gm' or not ((t.kind='player' and t.subject=me::text) or (t.kind='companion' and split_part(t.subject,':',1)=me::text)))) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  if action='map_remove' then if not gm and (sc.dynamic_vision or exists(select 1 from avatar_private.map_barriers mb where mb.scene_id=sid)) then raise exception 'MAP_GM_PLACE';end if;delete from avatar_private.map_tokens where id=t.id;
  else
   xx:=avatar_private.map_coord(args->'x',-5000,5000);yy:=avatar_private.map_coord(args->'y',-5000,5000);v_route:=coalesce(args->'route','[]');v_feet:=0;
   if v_route<>'[]'::jsonb then
    perform avatar_private.map_validate_points(v_route,2,300);
    if abs((v_route->0->>'x')::numeric-t.x)>.001 or abs((v_route->0->>'y')::numeric-t.y)>.001 or abs((v_route->-1->>'x')::numeric-xx)>.001 or abs((v_route->-1->>'y')::numeric-yy)>.001 then raise exception 'INVALID_MAP_ROUTE';end if;
    select coalesce((select grid from avatar_private.campaign_maps where scene_id=sid),'square') into grid_kind;
    select coalesce(sum(case when grid_kind='hex' then greatest(abs(dx-dy/sqrt(3::numeric)),abs(2*dy/sqrt(3::numeric)),abs(dx+dy/sqrt(3::numeric))) else greatest(abs(dx),abs(dy)) end)*5,0) into v_feet from (select (j->>'x')::numeric-lag((j->>'x')::numeric) over(order by ord) dx,(j->>'y')::numeric-lag((j->>'y')::numeric) over(order by ord) dy from jsonb_array_elements(v_route) with ordinality x(j,ord)) a;
    v_feet:=round(v_feet,1);
   end if;
   size_r:=.4*avatar_private.size_width(avatar_private.size_rank(t,avatar_private.map_subject(cid,t.kind,t.subject)));
   segs:=avatar_private.lighting_segments(sid,true);
   if cardinality(segs)>0 then
    prevx:=t.x;prevy:=t.y; clipped:='[]'::jsonb;
    for p in select value from jsonb_array_elements(case when v_route='[]'::jsonb then jsonb_build_array(jsonb_build_object('x',xx,'y',yy)) else v_route end) loop
     a:=(p->>'x')::numeric;b:=(p->>'y')::numeric;
     if not avatar_private.size_clear(prevx,prevy,a,b,segs,size_r) then
      if args->'stop_at_wall' is distinct from 'true'::jsonb then raise exception 'MAP_BLOCKED';end if;
      -- A hidden or recently changed obstacle can be missing from the local projection.
      frac_lo:=0; frac_hi:=1;
      for i in 1..28 loop
       frac_mid:=(frac_lo+frac_hi)/2;
       xx:=round(prevx+(a-prevx)*frac_mid,4); yy:=round(prevy+(b-prevy)*frac_mid,4);
       if avatar_private.size_clear(prevx,prevy,xx,yy,segs,size_r) then frac_lo:=frac_mid; else frac_hi:=frac_mid;end if;
      end loop;
      xx:=round(prevx+(a-prevx)*frac_lo,4); yy:=round(prevy+(b-prevy)*frac_lo,4);
      if not avatar_private.size_clear(prevx,prevy,xx,yy,segs,size_r) then xx:=prevx;yy:=prevy;end if;
      if v_route<>'[]'::jsonb then
       if xx<>prevx or yy<>prevy then clipped:=clipped||jsonb_build_array(jsonb_build_object('x',xx,'y',yy));end if;
       v_route:=case when jsonb_array_length(clipped)>1 then clipped else '[]'::jsonb end;
       select round(coalesce(sum(case when grid_kind='hex' then greatest(abs(dx-dy/sqrt(3::numeric)),abs(2*dy/sqrt(3::numeric)),abs(dx+dy/sqrt(3::numeric))) else greatest(abs(dx),abs(dy)) end)*5,0),1) into v_feet from (select (j->>'x')::numeric-lag((j->>'x')::numeric) over(order by ord) dx,(j->>'y')::numeric-lag((j->>'y')::numeric) over(order by ord) dy from jsonb_array_elements(v_route) with ordinality z(j,ord)) steps;
      end if;
      exit;
     end if;
     if v_route<>'[]'::jsonb then clipped:=clipped||jsonb_build_array(p);end if;
     prevx:=a;prevy:=b;
    end loop;
   end if;
   update avatar_private.map_tokens set x=xx,y=yy,route=v_route,feet=v_feet,revision=revision+1 where id=t.id;
  end if;
 elsif action='map_effects' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  eff:=args->'effects';
  if jsonb_typeof(eff) is distinct from 'array' or jsonb_array_length(eff)>15 then raise exception 'INVALID_MAP_EFFECT';end if;
  if exists(select 1 from jsonb_array_elements(eff) j where jsonb_typeof(j)<>'string' or j#>>'{}' not in ('blinded','charmed','deafened','exhaustion','frightened','grappled','incapacitated','invisible','paralyzed','petrified','poisoned','prone','restrained','stunned','unconscious')) then raise exception 'INVALID_MAP_EFFECT';end if;
  update avatar_private.map_tokens set fx175=(select coalesce(jsonb_agg(j),'[]') from jsonb_array_elements(t.fx175) j where eff?(j->>'k')),effects=(select coalesce(jsonb_agg(distinct j),'[]') from jsonb_array_elements(eff) j),revision=revision+1 where id=t.id;
 elsif action='map_draw' then
  k:=args->>'kind';pts:=args->'points';col:=args->>'color';
  if k is null or k not in ('rect','triangle','ellipse','line','free','poly') or col is null or col !~ '^#[0-9a-fA-F]{6}$' then raise exception 'INVALID_DRAWING';end if;
  perform avatar_private.map_validate_points(pts,2,case when k in ('rect','triangle','ellipse','line') then 2 else 300 end);
  if (select count(*) from avatar_private.map_drawings where scene_id=sid)>=300 then raise exception 'MAP_LIMIT';end if;
  ly:=coalesce(args->>'layer','drawing');if ly not in ('drawing','decoration','gm') or (not gm and ly<>'drawing') then raise exception 'ACCESS_DENIED';end if;
  insert into avatar_private.map_drawings(campaign_id,scene_id,author,kind,points,color,closed,layer) values(cid,sid,me,k,pts,col,coalesce(args->'closed'='true',false),ly);
 elsif action in ('map_edit_drawing','map_erase') then
  select * into d from avatar_private.map_drawings where scene_id=sid and id=(args->>'drawing_id')::uuid and (gm or author=me) for update;
  if not found or d.locked or (not gm and d.layer='gm') then raise exception 'ACCESS_DENIED';end if;
  if action='map_edit_drawing' or args?'revision' then
   if (args->>'revision')::bigint is distinct from d.revision then raise exception 'MAP_CONFLICT';end if;
  end if;
  if action='map_erase' then delete from avatar_private.map_drawings where id=d.id;
  else
   pts:=args->'points';col:=args->>'color';
   if col is null or col !~ '^#[0-9a-fA-F]{6}$' then raise exception 'INVALID_DRAWING';end if;
   perform avatar_private.map_validate_points(pts,2,case when d.kind in ('rect','triangle','ellipse','line') then 2 else 300 end);
   if d.kind in ('rect','triangle','ellipse','line') and jsonb_array_length(pts)<>2 then raise exception 'INVALID_DRAWING';end if;
   update avatar_private.map_drawings set points=pts,color=col,closed=case when d.kind='poly' and jsonb_array_length(pts)>=3 then coalesce(args->'closed'='true',false) else d.closed end,revision=revision+1 where id=d.id;
  end if;
 elsif action in ('map_grid','map_image','map_image_transform') then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  insert into avatar_private.campaign_maps(campaign_id,scene_id) values(cid,sid) on conflict do nothing;
  select * into m from avatar_private.campaign_maps where scene_id=sid for update;
  if m.background_locked then raise exception 'MAP_LOCKED';end if;
  if (args->>'revision')::bigint is distinct from m.revision then raise exception 'MAP_CONFLICT';end if;
  if action='map_grid' then
   if coalesce(args->>'grid','') not in ('square','hex') then raise exception 'INVALID_MAP_GRID';end if;
   update avatar_private.campaign_maps set grid=args->>'grid',revision=revision+1 where scene_id=sid;
  elsif action='map_image' then
   pic:=args->>'image';
   if pic is null or length(pic)>2200000 or (pic<>'' and pic !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$') then raise exception 'INVALID_MAP_IMAGE';end if;
   update avatar_private.campaign_maps set image=pic,image_version=image_version+1,revision=revision+1,
    image_x=avatar_private.map_coord(args->'x',-5000,5000),image_y=avatar_private.map_coord(args->'y',-5000,5000),
    image_w=avatar_private.map_coord(args->'w',0.25,1000),image_h=avatar_private.map_coord(args->'h',0.25,1000) where scene_id=sid;
  else
   if m.image='' then raise exception 'INVALID_MAP_IMAGE';end if;
   update avatar_private.campaign_maps set revision=revision+1,image_x=avatar_private.map_coord(args->'x',-5000,5000),image_y=avatar_private.map_coord(args->'y',-5000,5000),image_w=avatar_private.map_coord(args->'w',0.25,1000),image_h=avatar_private.map_coord(args->'h',0.25,1000) where scene_id=sid;
  end if;
 else raise exception 'ACCESS_DENIED';end if;
 perform avatar_private.combat_signal(cid);
 snapshot:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');if not gm then perform avatar_private.lighting_remember(sid,me,snapshot);end if;return snapshot;
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.use_reserve(cid uuid, sid uuid, me uuid, gm boolean, args jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 ft avatar_private.map_tokens%rowtype; ff jsonb;fs jsonb;
 tok avatar_private.map_tokens%rowtype; h jsonb; prof jsonb; st jsonb; el text; lvl int; arch text; second_arch text;
 bill int; heat int; extra int:=0; boost int:=0; used int; capacity int; pool int; lunar int:=0; spent int; discount int:=0;
 tech text:=args->>'tech'; a jsonb:=args->'params'; qty int; power int; frost int; pressure int:=0; fan boolean:=false;
 summary jsonb:=args->'report'; targets jsonb:='[]'; spared jsonb:='[]'; item jsonb; shown jsonb; lookup jsonb; label text; tag text; nrow int; seen text[]:='{}';
 op text:=args->>'operation';modern boolean:=args?'operation';patch jsonb:=args->'state';parts jsonb:=args->'cells';
 maximum int;shorts int;refund int:=0;bs avatar_private.map_structures%rowtype;upkeep_cost int;given_cost int;given_heat int;
 actor_extent numeric;lava_tier int;lava_range numeric;
begin
 select * into tok from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
 if not found or not (gm and tok.kind='npc' or not gm and tok.kind='player' and tok.subject=me::text and tok.layer<>'gm') then raise exception 'ACCESS_DENIED';end if;
 perform 1 from public.avatar_character_sheets where owner=me for update;
 h:=avatar_private.map_subject(cid,tok.kind,tok.subject);
 actor_extent:=avatar_private.size_width(avatar_private.size_rank(tok,h))/2;
 if h is null or (gm and h->>'recordKind' is distinct from 'detailed') or coalesce(h->>'classId','') not in ('water','earth','air','fire','avatar','martial') then raise exception 'ACCESS_DENIED';end if;
 prof:=avatar_private.reserve_profile(h);
 if args->'expected' is distinct from prof or tok.revision is distinct from (args->>'revision')::bigint then raise exception 'RESERVE_CONFLICT';end if;
 el:=h->>'classId'; lvl:=coalesce((h->>'level')::int,0);
 if lvl not between 1 and 20 or jsonb_typeof(h->'resource') is distinct from 'number' then raise exception 'RESERVE_LIMIT';end if;
 st:=case when h->'calcState'->>'classId'=el then h->'calcState' else jsonb_build_object('classId',el) end;
 pool:=(h->>'resource')::int;
 maximum:=greatest(pool,coalesce((h->>'resBonus')::int,0)+(array[4,5,6,7,9,10,11,12,14,15,16,17,19,20,21,22,24,26,28,30])[lvl]);
 shorts:=coalesce((h->>'shorts')::int,0);
 if modern then
  if octet_length(args::text)>180000 or jsonb_typeof(patch) is distinct from 'object' or octet_length(patch::text)>48000 then raise exception 'RESERVE_LIMIT';end if;
  select coalesce(jsonb_object_agg(k,v),'{}') into patch from jsonb_each(patch) z(k,v) where k in ('phase','cold','eclipse','school','mode','values','discountUsed','fanUsed','metalDiscount','lavaDiscount','surgeUses','healUsed','toughUsed','capUsed','avRounds','avUses','avForm','avFlags','avSpiritRounds','avFlash','avFireUsed');
  if patch?'values' and jsonb_typeof(patch->'values')<>'object' then raise exception 'RESERVE_LIMIT';end if;
  used:=greatest(0,coalesce((st->>'used')::int,0));
  spent:=greatest(0,coalesce((st->>'moonSpent')::int,0));
  if op in ('resetRound','rest','shortRest','capstone','avEnd') then
   if op='rest' then pool:=maximum;spent:=0;shorts:=0;
   elsif op='shortRest' then
    if shorts>=2 then raise exception 'RESERVE_LIMIT';end if;
    shorts:=shorts+1;pool:=least(maximum,pool+(2+(lvl-1)/4)*case when lvl>=18 then 2 else 1 end);
   elsif op='capstone' then
    if lvl<>20 or st->'capUsed'='true'::jsonb then raise exception 'RESERVE_LIMIT';end if;pool:=least(maximum,pool+6);
   elsif op='avEnd' and el<>'avatar' then raise exception 'RESERVE_LIMIT';end if;
   if op in ('rest','shortRest','resetRound') then
    used:=0;update avatar_private.map_structures set paid=false where scene_id=sid and owner_id=me and hero_id=h->>'id';
   end if;
   st:=st||patch||jsonb_build_object('used',used,'moonSpent',spent);
  elsif op in ('apply','maintain') then
   if op='maintain' then
    select * into bs from avatar_private.map_structures where scene_id=sid and id=(args->>'structure_id')::uuid and owner_id=me and hero_id=h->>'id' and not paid and upkeep>0 for update;
    if not found then raise exception 'RESERVE_CONFLICT';end if;
    bill:=bs.upkeep;heat:=bill;patch:='{}';tech:='maintain';
    summary:=jsonb_build_object('title','Поддержание · '||(bs.data->>'type'),'shape','Конструкция','ds','[]'::jsonb,'generic',true);
    update avatar_private.map_structures set paid=true where id=bs.id;
   else
    if not coalesce(tech=any(array['attack','area','defense','move','hold','heal','cleanse','ice','swamp','plants','mist','blood','gift','hurricane','summon','projection','blessing','sound','void','breath','flight','dome','redirect','sunheal','firezone','ignite','lightning','blast','heat','press','armor','shadow','metal','lava','sand','glass','martial_attack','martial_guard','martial_check','martial_recover','strategy_plan','strategy_order','strategy_analysis','strategy_support','kyoshi_react','chi_block','beast_stats','beast_team','beast_support','yuyan_shot','av_state','av_combo','av_guard','av_shift','av_spirit','av_energy','av_rescue','av_suppress','av_space','av_collect','av_restore','av_sequence','av_maneuver','av_cycle','av_projection','av_cleanse','av_spirit_guard','av_pact','av_spirit_form','av_flash','av_will','av_teach','av_advice','av_economy','av_mentor_restore']),false) or jsonb_typeof(a) is distinct from 'object' then raise exception 'RESERVE_LIMIT';end if;
    bill:=(args->>'cost')::int;heat:=(args->>'load')::int;refund:=coalesce((args->>'recovery')::int,0);
    if bill is null or heat is null or bill not between 0 and 100 or heat not between 0 and 20 or refund not between 0 and (case when tech='martial_recover' and el='martial' then 6 when tech='av_restore' and el='avatar' then 2 when tech='av_cycle' and el='avatar' then 1 else 0 end) then raise exception 'RESERVE_LIMIT';end if;
    if el='water' and tech not in ('heal','cleanse','ice','swamp','plants','mist','blood','gift','attack','area','defense','move','hold') then raise exception 'RESERVE_LIMIT';end if;
if el='air' and tech not in ('hurricane','summon','projection','blessing','sound','void','breath','flight','dome','redirect','attack','area','defense','move','hold') then raise exception 'RESERVE_LIMIT';end if;
if el='fire' and tech not in ('sunheal','firezone','ignite','lightning','blast','heat','attack','area','defense','move','hold') then raise exception 'RESERVE_LIMIT';end if;
if el='earth' and tech not in ('press','armor','shadow','metal','lava','sand','glass','attack','area','defense','move','hold') then raise exception 'RESERVE_LIMIT';end if;
if el='martial' and tech not in ('martial_attack','martial_guard','martial_check','martial_recover','strategy_plan','strategy_order','strategy_analysis','strategy_support','kyoshi_react','chi_block','beast_stats','beast_team','beast_support','yuyan_shot') then raise exception 'RESERVE_LIMIT';end if;
    qty:=coalesce((a->>'v')::int,0);
    if tech='lava' then
     lava_tier:=case when el='earth' and lvl>=3 and h->>'mainSub'='earth-3' then lvl when el in ('earth','avatar') and lvl>=7 and h->>'secondSub'='earth-3' then 3 else 0 end;
     lava_range:=case when lvl=20 then 18 when lvl>=17 then 15 when lvl>=13 then 12 when lvl>=9 then 10 when lvl>=5 then 8 else 6 end;
     if el='avatar' and coalesce((st->>'avRounds')::int,0)>0 then lava_range:=floor(lava_range*(case when st->>'avForm'='scale' then 2 else 1.5 end));end if;
     discount:=case when lava_tier>=14 and a->'melt'='true'::jsonb and st->'lavaDiscount' is distinct from 'true'::jsonb then 1 else 0 end;
     if lava_tier=0 or qty<1 or jsonb_typeof(a->'melt') is distinct from 'boolean' or heat<>qty*(case when a->'melt'='true'::jsonb then 2 else 1 end) or bill<>heat-discount or coalesce((a->>'turns')::int,0) not between 1 and 10 or
       jsonb_array_length(parts)>qty*(case when lava_tier>=14 then 4 else 2 end) then raise exception 'RESERVE_LIMIT';end if;
     patch:=patch||jsonb_build_object('lavaDiscount',discount=1 or coalesce(st->'lavaDiscount'='true'::jsonb,false));
     summary:=summary||jsonb_build_object('title','Сила вулкана · лавовая зона','generic',false,'ds',jsonb_build_array(jsonb_build_object('count',case when lava_tier>=10 then 3 else 2 end,'die',6)),'bonus',0);
    end if;
    if tech='hold' and (qty not between 1 and 10 or bill<>case when a->'reuse'='true'::jsonb then 0 else qty end or heat<>bill or (a->'stable'='true'::jsonb and coalesce(args->>'element','') not in ('water','earth'))) then raise exception 'RESERVE_LIMIT';end if;
    if tech='ice' and (qty<1 or heat<>qty*2 or bill<>case when (lvl>=3 and h->>'mainSub'='water-1') or (lvl>=7 and h->>'secondSub'='water-1') then qty else 2*qty end) then raise exception 'RESERVE_LIMIT';end if;
    if tech='glass' and (qty<1 or heat<>qty*(case when a->>'kind'='shape' then 1 else 2 end) or bill<>heat) then raise exception 'RESERVE_LIMIT';end if;
    if tech='metal' and (qty<1 or heat<>qty*(case when a->'thick'='true'::jsonb then 2 else 1 end)+coalesce((a->>'p')::int,0) or bill<>heat-(case when lvl>=14 and h->>'mainSub'='earth-2' and a->'thick'='true'::jsonb and st->'metalDiscount' is distinct from 'true'::jsonb then 1 else 0 end)) then raise exception 'RESERVE_LIMIT';end if;
    if tech='press' and (qty<1 or heat<>2*qty or bill<>heat) then raise exception 'RESERVE_LIMIT';end if;
    if el<>'avatar' and (tech in ('attack','area','firezone') or (tech='move' and a->>'kind'='mass')) then
     given_cost:=bill;given_heat:=heat;
  arch:=case when lvl>=3 then h->>'mainSub' else '' end;
  second_arch:=case when lvl>=7 then h->>'secondSub' else '' end;
  qty:=coalesce((a->>'v')::int,0);power:=coalesce((a->>'p')::int,0);frost:=coalesce((a->>'freeze')::int,0);
  if tech='attack' then
   extra:=coalesce((a->>'effects')::int,0);
   pressure:=coalesce((a->>'press')::int,0);
   fan:=el='air' and (coalesce((a->>'fan')::boolean,false) or coalesce((a->>'legendFan')::boolean,false));
  elsif tech='area' and a->'press'='true'::jsonb then pressure:=1;
  elsif tech='firezone' and a->'strong'='true'::jsonb then
   if lvl<14 or arch is distinct from 'fire-0' then raise exception 'RESERVE_LIMIT';end if;boost:=1;
  end if;
  if qty not between 0 and 7 or power not between 0 and 7 or frost not between 0 and qty or pressure not between 0 and qty or extra not between 0 and 7 or (qty=0 and (tech<>'attack' or power+extra>0 or fan)) or (fan and st->'fanUsed'='true'::jsonb) then raise exception 'RESERVE_LIMIT';end if;
  heat:=qty+power+frost+pressure+extra+boost;
  if arch='water-1' or second_arch='water-1' then discount:=frost;
  elsif (arch='fire-0' or second_arch='fire-0') and qty+power+boost>=2 and st->'discountUsed' is distinct from 'true'::jsonb then discount:=1;st:=st||'{"discountUsed":true}'::jsonb;end if;
  if fan then st:=st||'{"fanUsed":true}'::jsonb;end if;
  bill:=heat-discount;
 if given_cost<>bill or given_heat<>heat then raise exception 'RESERVE_LIMIT';end if;
    end if;
   end if;
   capacity:=(array[2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,6,6,6,7])[lvl];
   if el='avatar' and (coalesce((st->>'avRounds')::int,0)>0 or tech='av_state') then capacity:=capacity+case when lvl>=15 then 2 else 1 end+case when lvl>=10 and h->>'mainSub'='avatar-3' then 1 else 0 end;end if;
   st:=st||patch;
   if el='fire' and lvl<15 and (st->>'phase'='night' or (st->'cold'='true'::jsonb and (lvl<6 or h->>'mainSub' is distinct from 'fire-4'))) then capacity:=capacity-1;end if;
   if el='water' then
    if st->>'phase'='full' then capacity:=capacity+1;lunar:=2+(lvl-1)/4;
    elsif st->>'phase'='night' then lunar:=(3+(lvl-1)/4)/2;end if;
   end if;
   lunar:=least(bill,greatest(0,lunar-spent));
   if (heat>0 and used+heat>capacity) or pool<bill-lunar then raise exception 'RESERVE_LIMIT';end if;
   pool:=least(maximum,pool-bill+lunar+refund);
   st:=st||jsonb_build_object('used',used+heat,'moonSpent',spent+lunar);
   if tech in ('hold','ice','press','metal','glass','lava') or (tech='sand' and a->>'kind' in ('convert','sand')) then
    if jsonb_typeof(parts) is distinct from 'array' or jsonb_array_length(parts) not between 1 and 1200 or qty<1 or qty>10 or jsonb_array_length(parts)>greatest(1,qty*120) then raise exception 'RESERVE_LIMIT';end if;
    if (select count(*) from avatar_private.map_structures where scene_id=sid)>=250 then raise exception 'RESERVE_LIMIT';end if;
    for item in select value from jsonb_array_elements(parts) loop
     if jsonb_typeof(item->'x') is distinct from 'number' or jsonb_typeof(item->'y') is distinct from 'number' or abs((item->>'x')::numeric)>5000 or abs((item->>'y')::numeric)>5000 or
     ((item->>'x')::numeric-tok.x)^2+((item->>'y')::numeric-tok.y)^2>(coalesce(lava_range,40)+actor_extent)^2+0.00001 then raise exception 'RESERVE_LIMIT';end if;
    end loop;
    if tech<>'lava' and exists(select from avatar_private.map_structures z cross join lateral jsonb_array_elements(z.cells) oldcell where z.scene_id=sid and z.data->>'element' is distinct from 'lava' and (gm or not z.hidden) and parts @> jsonb_build_array(oldcell)) then raise exception 'RESERVE_CONFLICT';end if;
    upkeep_cost:=case when (tech='hold' and a->'stable' is distinct from 'true'::jsonb) or tech in ('metal','lava') then qty when tech='sand' then greatest(0,least(qty,coalesce((args->>'upkeep')::integer,qty))) else 0 end;
    if args->'dims' is not null and args->'dims'<>'null'::jsonb then
     if jsonb_typeof(args#>'{dims,w}') is distinct from 'number' or jsonb_typeof(args#>'{dims,h}') is distinct from 'number' or jsonb_typeof(args#>'{dims,d}') is distinct from 'number' or least((args#>>'{dims,w}')::numeric,(args#>>'{dims,h}')::numeric,(args#>>'{dims,d}')::numeric)<=0 or greatest((args#>>'{dims,w}')::numeric,(args#>>'{dims,h}')::numeric,(args#>>'{dims,d}')::numeric)>10000 or ceil((args#>>'{dims,w}')::numeric/5)*ceil((args#>>'{dims,d}')::numeric/5)<>jsonb_array_length(parts) then raise exception 'RESERVE_LIMIT';end if;
    end if;
    insert into avatar_private.map_structures(scene_id,owner_id,hero_id,hidden,cells,data,upkeep)
    values(sid,me,h->>'id',tok.layer='gm',parts,jsonb_build_object('type',left(summary->>'title',100),'element',case when tech='lava' then 'lava' else nullif(args->>'element','lava') end,'details',left(summary->>'details',1800),'dims',case when tech<>'lava' then args->'dims' end,'rotate',args->'rotate','shape',summary->>'shape','layer',args->'layer','creator',h->>'name'),upkeep_cost);
   end if;
  else raise exception 'RESERVE_LIMIT';end if;
  h:=h||jsonb_build_object('shorts',shorts);
 elsif args->'turn'='true'::jsonb then

  st:=st||'{"used":0,"discountUsed":false,"fanUsed":false,"metalDiscount":false,"lavaDiscount":false}'::jsonb;
 else
  if coalesce(tech,'') not in ('area','attack','firezone','move') or (tech='firezone' and el<>'fire') or (tech='move' and el<>'air') then raise exception 'RESERVE_LIMIT';end if;
  arch:=case when lvl>=3 then h->>'mainSub' else '' end;
  second_arch:=case when lvl>=7 then h->>'secondSub' else '' end;
  qty:=coalesce((a->>'v')::int,0);power:=coalesce((a->>'p')::int,0);frost:=coalesce((a->>'freeze')::int,0);
  if tech='attack' then
   extra:=coalesce((a->>'effects')::int,0);
   pressure:=coalesce((a->>'press')::int,0);
   fan:=el='air' and (coalesce((a->>'fan')::boolean,false) or coalesce((a->>'legendFan')::boolean,false));
  elsif tech='area' and a->'press'='true'::jsonb then pressure:=1;
  elsif tech='firezone' and a->'strong'='true'::jsonb then
   if lvl<14 or arch is distinct from 'fire-0' then raise exception 'RESERVE_LIMIT';end if;boost:=1;
  end if;
  if qty not between 0 and 7 or power not between 0 and 7 or frost not between 0 and qty or pressure not between 0 and qty or extra not between 0 and 7 or (qty=0 and (tech<>'attack' or power+extra>0 or fan)) or (fan and st->'fanUsed'='true'::jsonb) then raise exception 'RESERVE_LIMIT';end if;
  heat:=qty+power+frost+pressure+extra+boost;
  if arch='water-1' or second_arch='water-1' then discount:=frost;
  elsif (arch='fire-0' or second_arch='fire-0') and qty+power+boost>=2 and st->'discountUsed' is distinct from 'true'::jsonb then discount:=1;st:=st||'{"discountUsed":true}'::jsonb;end if;
  if fan then st:=st||'{"fanUsed":true}'::jsonb;end if;
  bill:=heat-discount;
  used:=greatest(0,coalesce((st->>'used')::int,0));
  capacity:=(array[2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,6,6,6,7])[lvl];
  if el='fire' and lvl<15 and (st->>'phase'='night' or (st->'cold'='true'::jsonb and (lvl<6 or arch is distinct from 'fire-4'))) then capacity:=capacity-1;end if;
  spent:=greatest(0,coalesce((st->>'moonSpent')::int,0));
  if el='water' then
   if st->>'phase'='full' then capacity:=capacity+1;lunar:=2+(lvl-1)/4;
   elsif st->>'phase'='night' then lunar:=(3+(lvl-1)/4)/2;end if;
  end if;
  lunar:=least(bill,greatest(0,lunar-spent));
  if used+heat>capacity or pool<bill-lunar then raise exception 'RESERVE_LIMIT';end if;
  pool:=pool-bill+lunar;
  st:=st||jsonb_build_object('used',used+heat,'moonSpent',spent+lunar);
 end if;
 if (modern and op in ('apply','maintain')) or (not modern and args->'turn' is distinct from 'true'::jsonb) then
  if jsonb_typeof(summary) is distinct from 'object' or octet_length(summary::text)>12000 or jsonb_typeof(summary->'ds') is distinct from 'array' or jsonb_array_length(summary->'ds')>10 then raise exception 'RESERVE_LIMIT';end if;
  for item in select value from jsonb_array_elements(summary->'ds') loop
   if coalesce((item->>'count')::int,0) not between 1 and 200 or coalesce((item->>'die')::int,0) not in (2,3,4,6,8,10,12,20,100) then raise exception 'RESERVE_LIMIT';end if;
  end loop;
  shown:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version')->'tokens';
  foreach tag in array array['targets','skipped'] loop
   for item in select value from jsonb_array_elements(args->tag) loop
    select j into lookup from jsonb_array_elements(shown) j where j->>'id'=item->>'id';
    if lookup is null or lookup->'revision' is distinct from item->'revision' or item->>'id'=tok.id::text or item->>'id'=any(seen) then raise exception 'RESERVE_CONFLICT';end if;
    seen:=array_append(seen,item->>'id');
    label:=coalesce(lookup->>'name','Фишка');
    if tag='targets' then targets:=targets||jsonb_build_array(jsonb_build_object('name',label));
    else spared:=spared||jsonb_build_array(label);end if;
   end loop;
  end loop;
  if ((tech in ('attack','area') or (tech='move' and (not modern or a->>'kind'='mass'))) and jsonb_array_length(targets)=0) or (tech='attack' and jsonb_array_length(targets)<>1) then raise exception 'RESERVE_CONFLICT';end if;
  if modern and op='apply' and args?'effect' then
   ff:=avatar_private.fx_clean(args->'effect',tok.id);
   if not ff?'left' or (ff->>'left')::int>99 or jsonb_array_length(targets)=0 then raise exception 'INVALID_MAP_EFFECT';end if;
   for item in select value from jsonb_array_elements(args->'targets') order by value->>'id' loop
    select * into ft from avatar_private.map_tokens where id=(item->>'id')::uuid and scene_id=sid for update;
    if not found or ft.revision is distinct from (item->>'revision')::bigint then raise exception 'RESERVE_CONFLICT';end if;
    if gm then
     select coalesce(jsonb_agg(j),'[]') into fs from jsonb_array_elements(avatar_private.fx_list(ft)) j where j->>'k'<>ff->>'k';
     fs:=fs||jsonb_build_array(ff);
     update avatar_private.map_tokens set fx175=fs,effects=avatar_private.fx_keys(fs),revision=revision+1 where id=ft.id;
    else
     select coalesce(jsonb_agg(j),'[]') into fs from jsonb_array_elements(ft.fx_requests) j where j->>'k'<>ff->>'k' or j->>'src'<>tok.id::text;
     if jsonb_array_length(fs)>=30 then raise exception 'MAP_LIMIT';end if;
     update avatar_private.map_tokens set fx_requests=fs||jsonb_build_array(ff),revision=revision+1 where id=ft.id;
    end if;
   end loop;
   summary:=summary||jsonb_build_object('details',left(coalesce(summary->>'details',''),2000)||chr(10)||avatar_private.fx_name(ff->>'k')||' · '||(ff->>'left')||' раунд.'||case when gm then '' else ' · запрос на фишке цели' end);
  end if;
  insert into avatar_private.reserve_events(scene_id,report) values(sid,(summary-'roll')||jsonb_build_object('actor',h->>'name','cost',bill,'targets',targets,'skipped',spared,'created',now(),'single',tech='attack','wave',tech='move' and (not modern or a->>'kind'='mass'),'zone',tech='firezone'));
  delete from avatar_private.reserve_events where scene_id=sid and id in (select id from avatar_private.reserve_events where scene_id=sid order by id desc offset 100);
 end if;
 st:=st||jsonb_build_object('reserveVersion',gen_random_uuid());
 select ord::int-1 into strict nrow from public.avatar_character_sheets sh cross join lateral jsonb_array_elements(sh.characters) with ordinality it(j,ord) where sh.owner=me and j->>'id'=h->>'id';
 update public.avatar_character_sheets set characters=jsonb_set(characters,array[nrow::text],h||jsonb_build_object('resource',pool,'calcState',st)) where owner=me;
 perform avatar_private.combat_signal(cid);
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.battle_action(cid uuid, me uuid, gm boolean, archived boolean, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare prev jsonb;old175 avatar_private.battles%rowtype;ft avatar_private.map_tokens%rowtype;fx jsonb;xs jsonb;ys jsonb;rec175 jsonb;entry175 jsonb;unit175 text;sid175 uuid;b avatar_private.battles%rowtype; u jsonb; e jsonb; h jsonb; arr jsonb:='[]'; p jsonb; chosen uuid[]; m avatar_private.members%rowtype; k text; n integer; ord jsonb; next_id text; seen boolean; wrapped boolean; wanted text; patch jsonb; rev bigint; num_players integer:=0; a jsonb; fields jsonb; event text; actor_label text; before_unit jsonb; npc_id text;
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
 if action='battle_back' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  prev:=b.previous_turn;
  if prev is null or (prev->>'revision')::bigint is distinct from b.revision or b.paused or
    (select id::text from avatar_private.map_scenes where campaign_id=cid and active) is distinct from prev->>'scene'
    or exists(select from avatar_private.combat_events where battle_id=b.id and status='pending')
  then raise exception 'BATTLE_CONFLICT';end if;
  for fx in select value from jsonb_array_elements(prev->'tokens') loop
   update avatar_private.map_tokens set effects=fx->'effects',fx175=fx->'data',revision=revision+1 where id=(fx->>'id')::uuid and scene_id=(prev->>'scene')::uuid and revision=(fx->>'rev')::bigint;
   if not found then raise exception 'BATTLE_CONFLICT';end if;
  end loop;
  if prev?'calc' then
   select j into strict entry175 from jsonb_array_elements(b.units) j where j->>'id'=b.turn_id and j->>'kind'='player';
   rec175:=avatar_private.combat_record(cid,entry175);
   if rec175 is null or rec175->'calcState' is distinct from prev->'afterCalc' then raise exception 'BATTLE_CONFLICT';end if;
   perform avatar_private.combat_store(cid,entry175,rec175||jsonb_build_object('calcState',prev->'calc'));
  end if;
  update avatar_private.battles set turn_id=prev->>'turn',round=(prev->>'round')::int,effects=prev->'effects',economy=prev->'economy',revision=revision+1,previous_turn=null,log=jsonb_build_array('Отмена перехода · раунд '||(prev->>'round'))||(log-199) where id=b.id;
  return '{}'::jsonb;
 end if;
 old175:=b;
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
 if action in ('battle_next','battle_end_turn') then
  select id into sid175 from avatar_private.map_scenes where campaign_id=cid and active;
  prev:=jsonb_build_object('revision',b.revision+1,'round',old175.round,'turn',old175.turn_id,'scene',sid175,'economy',old175.economy,'effects',old175.effects,'tokens','[]'::jsonb);
  for ft in select * from avatar_private.map_tokens where scene_id=sid175 and jsonb_array_length(effects)>0 order by id for update loop
   unit175:=avatar_private.fx_unit(ft.kind,ft.subject,old175.units);
   if unit175=old175.turn_id or (unit175 is null and b.round>old175.round) then
    xs:=avatar_private.fx_list(ft);
    if not coalesce((args->'skip_saves')='true'::jsonb,false) and unit175 is not null and (gm or ft.layer<>'gm' and ft.kind in ('player','companion') and split_part(ft.subject,':',1)=me::text) and exists(select from jsonb_array_elements(xs) j where j?'attr' and not j?'rolled') then raise exception 'FX_SAVE_DUE';end if;
    ys:=avatar_private.fx_tick(xs);
    if ys is distinct from xs then
     for fx in select value from jsonb_array_elements(xs) where value->>'left'='1' loop
      b.log:=jsonb_build_array('Снято · '||avatar_private.fx_name(fx->>'k')||' · '||left(coalesce(avatar_private.map_subject(cid,ft.kind,ft.subject)->>'name','Фишка'),80))||b.log;
     end loop;
     prev:=jsonb_set(prev,'{tokens}',(prev->'tokens')||jsonb_build_array(jsonb_build_object('id',ft.id,'rev',ft.revision+1,'effects',ft.effects,'data',ft.fx175)));
     update avatar_private.map_tokens set effects=avatar_private.fx_keys(ys),fx175=ys,revision=revision+1 where id=ft.id;
    end if;
   end if;
  end loop;
  select j into entry175 from jsonb_array_elements(b.units) j where j->>'id'=b.turn_id and j->>'kind'='player';
  if entry175 is not null then
   rec175:=avatar_private.combat_record(cid,entry175);
   if jsonb_typeof(rec175->'calcState')='object' then prev:=prev||jsonb_build_object('calc',rec175->'calcState');end if;
  end if;
  if exists(select from avatar_private.combat_events where battle_id=b.id and status='pending') then prev:=null;end if;
 end if;
 event:=case action when 'battle_initiative' then 'Инициатива обновлена' when 'battle_begin' then 'Начало боя' when 'battle_next' then 'Следующий ход' when 'battle_end_turn' then 'Игрок завершил ход' when 'battle_pause' then case when b.paused then 'Пауза' else 'Бой продолжен' end when 'battle_reset' then 'Инициатива сброшена' when 'battle_finish' then 'Сражение завершено' when 'battle_add' then 'Добавлен участник' when 'battle_remove' then 'Участник удалён' when 'battle_ability_add' then 'Добавлена способность' when 'battle_ability_remove' then 'Удалена способность' when 'battle_damage' then case when args->>'mode'='heal' then 'Лечение ' else 'Урон ' end||coalesce(args->>'amount','') when 'battle_update' then 'Параметры / видимость обновлены' else 'Изменение' end;
 if u is not null then
  actor_label:=case when u->>'kind'='player' then avatar_private.battle_hero(cid,u)->>'name' else u->>'name' end;
 end if;
 b.log:=jsonb_build_array('Раунд '||b.round||' · '||event||case when actor_label is not null then ' · '||actor_label else '' end)||b.log;
 select coalesce(jsonb_agg(j order by pos),'[]') into b.log from (select j,pos from jsonb_array_elements(b.log) with ordinality x(j,pos) order by pos limit 200) l;
 update avatar_private.battles set previous_turn=prev,units=b.units,round=b.round,turn_id=b.turn_id,status=b.status,paused=b.paused,log=b.log,revision=b.revision+1 where id=b.id;
 if prev?'calc' then
  update avatar_private.battles set previous_turn=prev||jsonb_build_object('afterCalc',avatar_private.combat_record(cid,entry175)->'calcState') where id=b.id;
 end if;
 return '{}'::jsonb;
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.combat_turn()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare u jsonb; n jsonb; st jsonb;
begin
 if old.previous_turn is not null and new.previous_turn is null and new.turn_id=old.previous_turn->>'turn' and new.round=(old.previous_turn->>'round')::int and new.log->>0 like 'Отмена перехода ·%' then return new;end if;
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
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.battle_view(cid uuid, me uuid, gm boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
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
 return jsonb_build_object('id',b.id,'name',b.name,'location',b.location,'status',b.status,'round',b.round,'turn_id',b.turn_id,'paused',b.paused,'revision',b.revision,'units',result,'canBack',gm and coalesce((b.previous_turn->>'revision')::bigint=b.revision,false),'log',case when gm then b.log else '[]'::jsonb end);
end $function$
;
