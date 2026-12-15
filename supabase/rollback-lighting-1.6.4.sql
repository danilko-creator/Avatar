create or replace function avatar_private.map_scene_view(cid uuid,sid uuid,me uuid,gm boolean,known_image text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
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
  result:=result||jsonb_build_array(v||jsonb_build_object('id',t.id,'kind',t.kind,'subject',case when gm or t.kind='player' or own then t.subject end,'x',t.x,'y',t.y,'revision',t.revision,'movable',(gm or own) and not t.locked,'locked',t.locked,'layer',t.layer,'route',case when gm or (not sc.fog_enabled and not sc.dynamic_vision) or own then t.route else '[]'::jsonb end,'feet',case when gm or (not sc.fog_enabled and not sc.dynamic_vision) or own then t.feet else 0 end));
 end loop;
 v:=jsonb_build_object('scene_id',sid,'scene_name',sc.name,'active_scene', (select id from avatar_private.map_scenes where campaign_id=cid and active),'scenes',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'active',s.active) order by s.created_at,s.id) from avatar_private.map_scenes s where s.campaign_id=cid and (gm or s.active)),'[]'),'fog_enabled',sc.fog_enabled,'fog',sc.fog,'background_locked',coalesce(m.background_locked,false),'grid',coalesce(m.grid,'square'),'revision',coalesce(m.revision,0),'image_version',case when sid=cid then to_jsonb(coalesce(m.image_version,0)) else to_jsonb(sid::text||':'||coalesce(m.image_version,0)::text) end,'image_x',coalesce(m.image_x,0),'image_y',coalesce(m.image_y,0),'image_w',coalesce(m.image_w,20),'image_h',coalesce(m.image_h,15),'tokens',result,'drawings',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'points',d.points,'color',d.color,'closed',d.closed,'revision',d.revision,'layer',d.layer,'locked',d.locked,'editable',(gm or d.author=me) and not d.locked,'manageable',gm or d.author=me) order by d.created_at,d.id) from avatar_private.map_drawings d where d.scene_id=sid and (gm or (d.layer<>'gm' and not exists(select 1 from jsonb_array_elements(d.points) p where not avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(p->>'x')::numeric,(p->>'y')::numeric) or not avatar_private.lighting_point(world,segments,(p->>'x')::numeric,(p->>'y')::numeric))))),'[]'),'pins',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'description',p.description,'x',p.x,'y',p.y,'visible',p.visible,'revision',p.revision) order by p.id) from avatar_private.map_pins p where p.scene_id=sid and (gm or (p.visible and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,p.x,p.y) and avatar_private.lighting_point(world,segments,p.x,p.y)))),'[]'));
 if known_image is distinct from (case when sid=cid then coalesce(m.image_version,0)::text else sid::text||':'||coalesce(m.image_version,0)::text end) then v:=v||jsonb_build_object('image',coalesce(m.image,''));end if;
 v:=v||jsonb_build_object('dynamic_vision',sc.dynamic_vision,'ambient',sc.ambient,'lighting_revision',sc.lighting_revision,'visible_cells',vc,'explored_cells',ec,'lighting_tints',case when sc.dynamic_vision and not gm then avatar_private.lighting_tints(world,segments,vc) else '[]'::jsonb end,'gm_place_only',sc.dynamic_vision or exists(select 1 from avatar_private.map_barriers mb where mb.scene_id=sid),
 'barriers',coalesce((select jsonb_agg(to_jsonb(b)-'scene_id' order by b.id) from avatar_private.map_barriers b where b.scene_id=sid and (gm or (b.kind='door' and avatar_private.lighting_point(world,avatar_private.lighting_segments_except(sid,b.id),(b.ax+b.bx)/2,(b.ay+b.by)/2) and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(b.ax+b.bx)/2,(b.ay+b.by)/2)))),'[]'),
 'lights',case when gm then coalesce((select jsonb_agg(to_jsonb(l)-'scene_id' order by l.id) from avatar_private.map_lights l where l.scene_id=sid),'[]') else '[]'::jsonb end);
 return v;
end $$;

-- Read-only GM preview uses the existing player visibility projection; no impersonation of writes.
create or replace function avatar_private.map_action(cid uuid,me uuid,gm boolean,archived boolean,action text,args jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text; d avatar_private.map_drawings%rowtype; sid uuid; sc avatar_private.map_scenes%rowtype; pin avatar_private.map_pins%rowtype; nm text; ly text; rect jsonb; snapshot jsonb; barrier avatar_private.map_barriers%rowtype; light avatar_private.map_lights%rowtype; segs lseg[]; prevx numeric; prevy numeric; rr numeric; br numeric; a numeric; b numeric; c numeric; e numeric;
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
 if archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if not gm and args?'scene_id' and args->>'scene_id'<>sid::text then raise exception 'MAP_CONFLICT';end if;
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
   segs:=avatar_private.lighting_segments(sid,true);
   if cardinality(segs)>0 then
    prevx:=t.x;prevy:=t.y;
    for p in select value from jsonb_array_elements(case when v_route='[]'::jsonb then jsonb_build_array(jsonb_build_object('x',xx,'y',yy)) else v_route end) loop
     a:=(p->>'x')::numeric;b:=(p->>'y')::numeric;
     if not avatar_private.lighting_clear(prevx,prevy,a,b,segs) then raise exception 'MAP_BLOCKED';end if;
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
end $$;

