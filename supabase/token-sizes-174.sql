-- Avatar 1.7.4. Keep map overrides local to the scene and the source sheet revision.
alter table avatar_private.map_tokens add column size_override smallint check(size_override between 0 and 5),add column size_source text;
create function avatar_private.size_base(k text,h jsonb) returns integer language sql immutable set search_path='' as $$
 select case when k='companion' then coalesce(('{"beast-19":[3,2],"beast-97":[0,0],"beast-99":[0,0],"beast-6":[3,2],"beast-12":[3,2],"beast-52":[3,2],"beast-24":[3,2],"beast-164":[3,2],"beast-47":[3,2],"beast-31":[2,1],"beast-62":[0,0],"beast-59":[1,0],"beast-14":[2,1],"beast-70":[0,0],"beast-108":[2,1],"beast-107":[3,2],"beast-105":[1,0],"beast-49":[3,2],"beast-48":[3,2],"beast-0":[4,3],"beast-109":[0,0],"beast-63":[0,0],"beast-56":[0,0],"beast-26":[3,2],"beast-114":[3,2],"beast-112":[0,0],"beast-77":[1,0],"beast-15":[1,0],"beast-50":[2,1],"beast-39":[1,0],"beast-27":[3,2],"beast-22":[1,0],"beast-104":[1,0],"beast-23":[1,0],"beast-60":[1,0],"beast-35":[3,2],"beast-94":[3,2],"beast-66":[1,0],"beast-95":[1,0],"beast-75":[2,1],"beast-2":[4,3],"beast-21":[1,0],"beast-51":[3,2],"beast-88":[4,3],"beast-167":[3,2],"beast-58":[3,2],"beast-5":[5,4],"beast-168":[1,0],"beast-86":[3,2],"beast-1":[4,3],"beast-87":[3,2],"beast-68":[3,2],"beast-38":[2,1],"beast-43":[3,2],"beast-98":[0,0],"beast-45":[3,2],"beast-29":[3,2],"beast-30":[3,2],"beast-10":[3,2],"beast-13":[3,2],"beast-4":[5,4],"beast-44":[3,2],"beast-20":[0,0],"beast-37":[2,1],"beast-36":[2,1],"beast-55":[0,0],"beast-159":[1,0],"beast-106":[3,2],"beast-73":[4,3],"beast-101":[2,1],"beast-7":[2,1],"beast-71":[2,1],"beast-78":[0,0],"beast-34":[3,2],"beast-111":[0,0],"beast-74":[0,0],"beast-65":[0,0],"beast-28":[3,2],"beast-40":[2,1],"beast-128":[3,2],"beast-42":[0,0],"beast-41":[3,2],"beast-83":[4,3],"beast-16":[0,0],"beast-8":[3,2],"beast-9":[2,1],"beast-32":[3,2],"beast-33":[3,2],"beast-90":[3,2],"beast-79":[2,1],"beast-64":[0,0],"beast-91":[3,2],"beast-89":[3,2],"beast-93":[3,2],"beast-3":[5,4],"beast-100":[0,0],"beast-82":[0,0],"beast-57":[0,0],"beast-151":[2,1],"beast-25":[4,3],"beast-61":[0,0]}'::jsonb -> (h->>'species') ->> (case when h->>'form'='1' then 1 else 0 end))::int,2)
 when (h->>'bodySize') ~ '^[0-5]$' then (h->>'bodySize')::int else 2 end
$$;
create function avatar_private.size_source(k text,h jsonb) returns text language sql immutable set search_path='' as $$
 select jsonb_build_array(h->>'id',avatar_private.size_base(k,h),h->>'species',h->>'form',h->>'sizeStamp')::text
$$;
create function avatar_private.size_rank(t avatar_private.map_tokens,h jsonb) returns integer language sql immutable set search_path='' as $$
 select case when t.size_override is not null and t.size_source=avatar_private.size_source(t.kind,h) then t.size_override::integer else avatar_private.size_base(t.kind,h) end
$$;
create function avatar_private.size_width(i integer) returns numeric language sql immutable set search_path='' as $$
 select (array[.5,1,1,2,3,4])[i+1]
$$;
create function avatar_private.size_clear(ax numeric,ay numeric,bx numeric,by numeric,edges lseg[],radius float8) returns boolean language sql immutable set search_path='' as $$
 select (ax=bx and ay=by) or not exists(
 select from unnest(edges) e where
 lseg(point(ax::float8,ay::float8),point(bx::float8,by::float8)) ?# e or
 (lseg(point(ax::float8,ay::float8),point(bx::float8,by::float8)) <-> e)+0.00009 < least(radius,point(ax::float8,ay::float8) <-> e))
$$;
revoke all on function avatar_private.size_base(text,jsonb),avatar_private.size_source(text,jsonb),avatar_private.size_rank(avatar_private.map_tokens,jsonb),avatar_private.size_width(integer),avatar_private.size_clear(numeric,numeric,numeric,numeric,lseg[],float8) from public,anon;
grant execute on function avatar_private.size_base(text,jsonb),avatar_private.size_source(text,jsonb),avatar_private.size_rank(avatar_private.map_tokens,jsonb),avatar_private.size_width(integer),avatar_private.size_clear(numeric,numeric,numeric,numeric,lseg[],float8) to authenticated;
CREATE OR REPLACE FUNCTION avatar_private.map_scene_view(cid uuid, sid uuid, me uuid, gm boolean, known_image text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare m avatar_private.campaign_maps%rowtype; t avatar_private.map_tokens%rowtype; h jsonb; cfg avatar_private.campaign_npcs%rowtype; result jsonb:='[]'; v jsonb; visible boolean; stats jsonb; own boolean; sc avatar_private.map_scenes%rowtype; world jsonb; segments lseg[]; vc integer[]:='{}'; ec integer[]:='{}';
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
  if gm or t.kind<>'npc' or 'conditions'=any(cfg.fields) then v:=v||jsonb_build_object('effects',t.effects);end if;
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
 return v;
end $function$
;
CREATE OR REPLACE FUNCTION avatar_private.map_action(cid uuid, me uuid, gm boolean, archived boolean, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare size_h jsonb; size_b int; size_i int; size_r float8; frac_lo numeric; frac_hi numeric; frac_mid numeric; clipped jsonb; m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text; d avatar_private.map_drawings%rowtype; sid uuid; sc avatar_private.map_scenes%rowtype; pin avatar_private.map_pins%rowtype; nm text; ly text; rect jsonb; snapshot jsonb; barrier avatar_private.map_barriers%rowtype; delta_x numeric; delta_y numeric; end_y numeric; len2 numeric; u1 numeric; u2 numeric; light avatar_private.map_lights%rowtype; segs lseg[]; prevx numeric; prevy numeric; rr numeric; br numeric; a numeric; b numeric; c numeric; e numeric;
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
  update avatar_private.map_tokens set effects=(select coalesce(jsonb_agg(distinct j),'[]') from jsonb_array_elements(eff) j),revision=revision+1 where id=t.id;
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
  insert into avatar_private.reserve_events(scene_id,report) values(sid,(summary-'roll')||jsonb_build_object('actor',h->>'name','cost',bill,'targets',targets,'skipped',spared,'created',now(),'single',tech='attack','wave',tech='move' and (not modern or a->>'kind'='mass'),'zone',tech='firezone'));
  delete from avatar_private.reserve_events where scene_id=sid and id in (select id from avatar_private.reserve_events where scene_id=sid order by id desc offset 100);
 end if;
 st:=st||jsonb_build_object('reserveVersion',gen_random_uuid());
 select ord::int-1 into strict nrow from public.avatar_character_sheets sh cross join lateral jsonb_array_elements(sh.characters) with ordinality it(j,ord) where sh.owner=me and j->>'id'=h->>'id';
 update public.avatar_character_sheets set characters=jsonb_set(characters,array[nrow::text],h||jsonb_build_object('resource',pool,'calcState',st)) where owner=me;
 perform avatar_private.combat_signal(cid);
end $function$
;
