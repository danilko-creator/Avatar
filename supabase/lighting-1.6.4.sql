do $migration$
declare fn regprocedure; src text;
begin
select oid::regprocedure, pg_get_functiondef(oid) into strict fn,src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_scene_view' and md5(prosrc)='ae6f07777227c0cc5af8e6ce81a8c6de';
src:=replace(src,$old$ 'lights',case when gm then coalesce((select jsonb_agg(to_jsonb(l)-'scene_id' order by l.id) from avatar_private.map_lights l where l.scene_id=sid),'[]') else '[]'::jsonb end);
$old$,$new$ 'collision_edges',case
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
 'lights',case when gm then coalesce((select jsonb_agg(to_jsonb(l)-'scene_id' order by l.id) from avatar_private.map_lights l where l.scene_id=sid),'[]') when not sc.dynamic_vision then
 coalesce((select jsonb_agg(jsonb_build_object('x',l.x,'y',l.y,'radius_feet',l.radius_feet,'brightness',l.brightness,'color',l.color,'enabled',true)) from avatar_private.map_lights l where l.scene_id=sid and l.enabled and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,l.x,l.y)),'[]') else '[]'::jsonb end);
$new$);
execute src;
select oid::regprocedure, pg_get_functiondef(oid) into strict fn,src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action' and md5(prosrc)='3c89d65d9cfc79c6820d4caee79bc42b';
src:=replace(src,$old$declare m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text; d avatar_private.map_drawings%rowtype; sid uuid; sc avatar_private.map_scenes%rowtype; pin avatar_private.map_pins%rowtype; nm text; ly text; rect jsonb; snapshot jsonb; barrier avatar_private.map_barriers%rowtype; light avatar_private.map_lights%rowtype; segs lseg[]; prevx numeric; prevy numeric; rr numeric; br numeric; a numeric; b numeric; c numeric; e numeric;
$old$,$new$declare m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text; d avatar_private.map_drawings%rowtype; sid uuid; sc avatar_private.map_scenes%rowtype; pin avatar_private.map_pins%rowtype; nm text; ly text; rect jsonb; snapshot jsonb; barrier avatar_private.map_barriers%rowtype; delta_x numeric; delta_y numeric; end_y numeric; len2 numeric; u1 numeric; u2 numeric; light avatar_private.map_lights%rowtype; segs lseg[]; prevx numeric; prevy numeric; rr numeric; br numeric; a numeric; b numeric; c numeric; e numeric;
$new$);
src:=replace(src,$old$   if (select count(*) from avatar_private.map_barriers where scene_id=sid)>=200 then raise exception 'MAP_LIMIT';end if;
$old$,$new$   -- Cut a single wall atomically, with optimistic concurrency and server-side projection.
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
$new$);
execute src;
end $migration$;
