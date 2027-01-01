create table avatar_private.backup_before_18 as select proname,pg_get_functiondef(oid) as source from pg_proc where pronamespace='avatar_private'::regnamespace and proname in ('map_action','map_scene_view','battle_action','zone_run','quick177');
revoke all on avatar_private.backup_before_18 from public,anon,authenticated;
alter table avatar_private.backup_before_18 enable row level security;
alter table avatar_private.map_tokens add column altitude18 int not null default 0,add column speed18 int,add column spent18 numeric not null default 0,add column dash18 boolean not null default false,add column bag18 jsonb not null default '[]';
alter table avatar_private.members add column floor18 uuid references avatar_private.map_scenes(id) on delete set null;
create table avatar_private.props18(
 id uuid primary key default gen_random_uuid(),scene uuid not null references avatar_private.map_scenes(id) on delete cascade,
 k text not null check(k in ('chest','note','trap','gate')),name text not null,body text not null,hidden boolean not null,spent boolean not null default false,
 x numeric not null,y numeric not null,power int not null check(power between 0 and 999),dest uuid references avatar_private.map_scenes(id) on delete cascade,tx numeric,ty numeric,
 rev int not null default 1,unique(scene,x,y),check(k<>'gate' or (dest is not null and tx is not null and ty is not null)));
create table avatar_private.chat18(
 id bigint generated always as identity primary key,campaign uuid not null references avatar_private.campaigns(id) on delete cascade,
 sender uuid not null,recipient uuid,author text not null,secret boolean not null,body text not null,rolls jsonb,stamp timestamptz not null default now());
create index on avatar_private.chat18(campaign,id desc);
alter table avatar_private.chat18 enable row level security;
alter table avatar_private.props18 enable row level security;
revoke all on avatar_private.props18,avatar_private.chat18 from public,anon,authenticated;
create function avatar_private.pace18(t avatar_private.map_tokens,h jsonb) returns int language sql immutable set search_path='' as $$
 select coalesce(t.speed18,case when h->>'speed' ~ '^[0-9]{1,3}$' then least(500,(h->>'speed')::int) end,30)
$$;
create function avatar_private.floor_for18(c uuid,u uuid,base uuid) returns uuid language sql stable set search_path='' as $$
 select coalesce((select m.floor18 from avatar_private.members m join avatar_private.map_scenes s on s.id=m.floor18 and s.campaign_id=c where m.campaign_id=c and m.user_id=u and m.status='approved'),base)
$$;
create function avatar_private.chat_send18(c uuid,u uuid,a jsonb) returns void language plpgsql set search_path='' as $$
declare dest uuid;boss uuid;nm text;hide boolean:=coalesce(a->>'to'='secret',false);msg text:=left(trim(a->>'body'),800);d int;cnt int;bonus int;total int;r int;rolls jsonb;
begin
 select owner into strict boss from avatar_private.campaigns where id=c;
 select case when u=boss then 'Мастер' else coalesce(avatar_private.map_subject(c,'player',u::text)->>'name',label,'Игрок') end into strict nm from avatar_private.members where campaign_id=c and user_id=u and status='approved';
 if hide then dest:=boss;
 elsif coalesce(a->>'to','all')<>'all' then
  dest:=(a->>'to')::uuid;
  if not exists(select from avatar_private.members where campaign_id=c and user_id=dest and status='approved') then raise exception 'ACCESS_DENIED';end if;
 end if;
 if a?'die' then
  d:=(a->>'die')::int;cnt:=(a->>'count')::int;bonus:=(a->>'bonus')::int;
  if not coalesce(d in (4,6,8,10,12,20) and cnt between 1 and 50 and bonus between -999 and 999,false) then raise exception 'INVALID_ROLL';end if;
  rolls:='[]';total:=bonus;
  for j in 1..cnt loop r:=1+floor(random()*d)::int;rolls:=rolls||jsonb_build_object('s',d,'n',r);total:=total+r;end loop;
  msg:=cnt||'к'||d||case when bonus=0 then '' when bonus>0 then '+'||bonus else bonus::text end||' = '||total||' · '||(select string_agg(value->>'n',', ') from jsonb_array_elements(rolls));
 end if;
 if coalesce(msg,'')='' then raise exception 'EMPTY_MESSAGE';end if;
 insert into avatar_private.chat18(campaign,sender,recipient,author,secret,body,rolls) values(c,u,dest,nm,hide,msg,rolls);
 delete from avatar_private.chat18 where campaign=c and id in (select id from avatar_private.chat18 where campaign=c order by id desc offset 500);
end $$;
create function avatar_private.cross18(t avatar_private.map_tokens,o avatar_private.props18) returns uuid language plpgsql set search_path='' as $$
declare auras jsonb;
begin
 if o.dest is null or not exists(select from avatar_private.map_scenes where campaign_id=t.campaign_id and id=o.dest) then raise exception 'MAP_CONFLICT';end if;
 if exists(select from avatar_private.map_tokens where scene_id=o.dest and kind=t.kind and subject=t.subject and id<>t.id) then raise exception 'FLOOR_DUPLICATE';end if;
 if exists(select from avatar_private.map_scenes s,jsonb_array_elements(s.strikes) j where s.id=t.scene_id and (j->>'src'=t.id::text or exists(select from jsonb_array_elements(j->'rows') rr where rr->>'id'=t.id::text))) then raise exception 'PENDING_STRIKE';end if;
 if t.scene_id<>o.dest then
  select jsonb_agg(z) into auras from avatar_private.map_scenes s,jsonb_array_elements(s.zones176) z where s.id=t.scene_id and z->>'aura'='true' and z->>'src'=t.id::text;
  if auras is not null then
   update avatar_private.map_scenes set zones176=coalesce((select jsonb_agg(z) from jsonb_array_elements(zones176) z where not auras@>jsonb_build_array(z)),'[]'),zrev=zrev+1 where id=t.scene_id;
   update avatar_private.map_scenes set zones176=zones176||auras,zrev=zrev+1 where id=o.dest;
  end if;
 end if;
 update avatar_private.map_tokens set scene_id=o.dest,x=o.tx,y=o.ty,route='[]',feet=0,revision=revision+1 where id=t.id;
 if t.kind='player' then update avatar_private.members set floor18=case when exists(select from avatar_private.map_scenes where id=o.dest and active) then null else o.dest end where campaign_id=t.campaign_id and user_id::text=t.subject;end if;
 perform avatar_private.zone_run(t.campaign_id,t.scene_id,'entry');
 return o.dest;
end $$;
create function avatar_private.live18(c uuid,s uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select from avatar_private.map_scenes where campaign_id=c and id=s and active) or exists(select from avatar_private.members where campaign_id=c and floor18=s and status='approved')
$$;
revoke all on function avatar_private.pace18(avatar_private.map_tokens,jsonb),avatar_private.floor_for18(uuid,uuid,uuid),avatar_private.chat_send18(uuid,uuid,jsonb),avatar_private.cross18(avatar_private.map_tokens,avatar_private.props18),avatar_private.live18(uuid,uuid) from public,anon,authenticated;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_scene_view';
if strpos(src,$old$if sc.active then select$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$if sc.active then select$old$,$new$if avatar_private.live18(cid,sid) then select$new$);
if strpos(src,$old$  result:=result||jsonb_build_array(v||$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$  result:=result||jsonb_build_array(v||$old$,$new$  v:=v||jsonb_build_object('alt',t.altitude18);
  if gm or own then
   v:=v||jsonb_build_object('pace',avatar_private.pace18(t,h),'spent',t.spent18,'dash',t.dash18,'bag',t.bag18,'limited',coalesce(fb.turn_id<>'' and not fb.paused and avatar_private.fx_unit(t.kind,t.subject,fb.units) is not null,false));
  end if;
  result:=result||jsonb_build_array(v||$new$);
if strpos(src,$old$ return v;$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$ return v;$old$,$new$ v:=v||jsonb_build_object(
 'objects18',coalesce((select jsonb_agg(case when gm then to_jsonb(o) else jsonb_build_object('id',o.id,'k',o.k,'name',o.name,'x',o.x,'y',o.y,'spent',o.spent,'rev',o.rev,'body',case when o.k='note' and exists(select from avatar_private.map_tokens p where p.scene_id=sid and p.kind='player' and p.subject=me::text and p.altitude18<=5 and greatest(abs(p.x-o.x),abs(p.y-o.y))<=1) then o.body end) end order by o.id) from avatar_private.props18 o where o.scene=sid and (gm or (not o.hidden and avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,o.x,o.y) and avatar_private.lighting_point(world,segments,o.x,o.y)))),'[]'),
 'chat18',coalesce((select jsonb_agg(to_jsonb(ch) order by ch.id desc) from (select id,author,body,rolls,stamp,secret,recipient is not null as personal,sender=me as mine,case when sender=me then recipient end as dest from avatar_private.chat18 where campaign=cid and me=auth.uid() and (recipient is null or recipient=me or (sender=me and not secret)) order by id desc limit 80) ch),'[]'),
 'contacts18',coalesce((select jsonb_agg(jsonb_build_object('id',p.user_id,'name',case when p.user_id=c.owner then 'Мастер' else coalesce(avatar_private.map_subject(cid,'player',p.user_id::text)->>'name',p.label,'Игрок') end)) from avatar_private.members p join avatar_private.campaigns c on c.id=p.campaign_id where p.campaign_id=cid and p.status='approved' and p.user_id<>me),'[]'));
 return v;$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action';
if strpos(src,$old$declare fb$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$declare fb$old$,$new$declare obj18 avatar_private.props18%rowtype;gate18 avatar_private.props18%rowtype;unit18 text;limit18 boolean;free18 boolean;cost18 numeric;left18 numeric;ratio18 numeric;dx18 numeric;dy18 numeric;len18 numeric;fb$new$);
if strpos(src,$old$ -- Use precisely$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$ -- Use precisely$old$,$new$ if not gm then sid:=avatar_private.floor_for18(cid,me,sid);end if;
 -- Use precisely$new$);
if strpos(src,$old$return avatar_private.map_scene_view(cid,sid,(args->>'preview_user')$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$return avatar_private.map_scene_view(cid,sid,(args->>'preview_user')$old$,$new$return avatar_private.map_scene_view(cid,avatar_private.floor_for18(cid,(args->>'preview_user')::uuid,sid),(args->>'preview_user')$new$);
if strpos(src,$old$if action in ('map_zone','map_size'$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$if action in ('map_zone','map_size'$old$,$new$if action in ('map_person18','map_object18','map_zone','map_size'$new$);
if strpos(src,$old$ if action='map_zone' then$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$ if action='map_zone' then$old$,$new$ if action='map_chat18' then
  perform avatar_private.chat_send18(cid,me,args);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_object18' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if args?'object' then
   select * into obj18 from avatar_private.props18 where scene=sid and id=(args->>'object')::uuid for update;
   if not found or obj18.rev is distinct from (args->>'rev')::int then raise exception 'MAP_CONFLICT';end if;
  end if;
  if args->>'op'='delete' then delete from avatar_private.props18 where id=obj18.id;
  elsif args->>'op'='hide' then update avatar_private.props18 set hidden=not hidden,rev=rev+1 where id=obj18.id;
  elsif args->>'op'='renew' then update avatar_private.props18 set spent=false,rev=rev+1 where id=obj18.id;
  else
   if obj18.id is null and (select count(*) from avatar_private.props18 where scene=sid)>=200 then raise exception 'MAP_LIMIT';end if;
   if args->>'k'='gate' and not exists(select from avatar_private.map_scenes where id=(args->>'dest')::uuid and campaign_id=cid and id<>sid) then raise exception 'INVALID_FLOOR';end if;
   if obj18.id is not null then delete from avatar_private.props18 where id=obj18.id;end if;
   insert into avatar_private.props18(id,scene,k,name,body,hidden,x,y,power,dest,tx,ty,rev,spent)
   values(coalesce(obj18.id,gen_random_uuid()),sid,args->>'k',left(args->>'name',60),left(coalesce(args->>'body',''),800),coalesce((args->>'hidden')::boolean,false),
   avatar_private.map_coord(args->'x',-5000,5000),avatar_private.map_coord(args->'y',-5000,5000),coalesce((args->>'power')::int,5),
   case when args->>'k'='gate' then (args->>'dest')::uuid end,avatar_private.map_coord(coalesce(args->'tx','0.5'),-5000,5000),avatar_private.map_coord(coalesce(args->'ty','0.5'),-5000,5000),coalesce(obj18.rev,0)+1,coalesce(obj18.spent and obj18.k=args->>'k',false));
  end if;
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_person18' then
  select * into t from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or (not gm and (t.locked or t.layer='gm' or t.kind not in ('player','companion') or split_part(t.subject,':',1)<>me::text)) then raise exception 'ACCESS_DENIED';end if;
  if t.revision is distinct from (args->>'revision')::bigint then raise exception 'MAP_CONFLICT';end if;
  unit18:=avatar_private.fx_unit(t.kind,t.subject,fb.units);
  limit18:=coalesce(fb.turn_id<>'' and not fb.paused and unit18 is not null and not (gm and coalesce(args->>'free'='true',false)),false);
  if args->>'op'='speed' and gm and (args->>'n')::int between 0 and 500 then
   update avatar_private.map_tokens set speed18=(args->>'n')::int where id=t.id;
  elsif args->>'op'='dash' and unit18 is not null and not t.dash18 and not fb.paused and coalesce((fb.economy->unit18->>'action')::int,0)=0 then
   perform avatar_private.quick177(cid,sid,me,gm,args||'{"op":"slot","slot":"action"}');
   update avatar_private.map_tokens set dash18=true where id=t.id;
  elsif args->>'op'='alt' and (args->>'n')::int between 0 and 500 then
   cost18:=abs(t.altitude18-(args->>'n')::int);
   if limit18 and cost18+t.spent18>avatar_private.pace18(t,avatar_private.map_subject(cid,t.kind,t.subject))*(1+t.dash18::int) then raise exception 'MOVE_LIMIT';end if;
   update avatar_private.map_tokens set altitude18=(args->>'n')::int,spent18=spent18+case when limit18 then cost18 else 0 end where id=t.id;
   if (args->>'n')::int=0 and cost18>0 and not (gm and coalesce(args->>'free'='true',false)) then
    select * into obj18 from avatar_private.props18 where scene=sid and abs(x-t.x)<.5 and abs(y-t.y)<.5 and not spent for update;
    if obj18.k='gate' then sid:=avatar_private.cross18(t,obj18);
    elsif obj18.k='trap' then perform avatar_private.zone_hp(cid,t,-obj18.power);update avatar_private.props18 set spent=true,hidden=false,rev=rev+1 where id=obj18.id;end if;
   end if;
  elsif args->>'op'='transfer' and gm then
   obj18.dest:=(args->>'dest')::uuid;obj18.tx:=t.x;obj18.ty:=t.y;sid:=avatar_private.cross18(t,obj18);
  elsif args->>'op'='take' then
   select * into obj18 from avatar_private.props18 where scene=sid and id=(args->>'object')::uuid and not spent and (gm or not hidden) for update;
   if not found or obj18.rev is distinct from (args->>'rev')::int or greatest(abs(t.x-obj18.x),abs(t.y-obj18.y))>1 or t.altitude18>5 or not exists(select from jsonb_array_elements(avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version')->'objects18') j where j->>'id'=obj18.id::text) then raise exception 'OUT_OF_REACH';end if;
   if obj18.k='gate' then sid:=avatar_private.cross18(t,obj18);
   elsif obj18.k in ('chest','trap') then
    if obj18.k='chest' and obj18.body<>'' then update avatar_private.map_tokens set bag18=bag18||to_jsonb(obj18.body) where id=t.id;end if;
    update avatar_private.props18 set spent=true,rev=rev+1 where id=obj18.id;
   end if;
  else raise exception 'ACCESS_DENIED';end if;
  update avatar_private.map_tokens set revision=revision+1 where id=t.id;
  perform avatar_private.zone_run(cid,sid,'entry');
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_zone' then$new$);
if strpos(src,$old$update avatar_private.map_scenes set active=false$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$update avatar_private.map_scenes set active=false$old$,$new$update avatar_private.members set floor18=null where campaign_id=cid;update avatar_private.map_scenes set active=false$new$);
if strpos(src,$old$or not sc.active then$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$or not sc.active then$old$,$new$or not avatar_private.live18(cid,sid) then$new$);
if strpos(src,$old$   update avatar_private.map_tokens set x=xx,y=yy,route=v_route,feet=v_feet,revision=revision+1 where id=t.id;$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$   update avatar_private.map_tokens set x=xx,y=yy,route=v_route,feet=v_feet,revision=revision+1 where id=t.id;$old$,$new$   free18:=gm and coalesce(args->>'free'='true',false);
   limit18:=coalesce(fb.turn_id<>'' and not fb.paused and avatar_private.fx_unit(t.kind,t.subject,fb.units) is not null and not free18,false);
   left18:=greatest(0,avatar_private.pace18(t,avatar_private.map_subject(cid,t.kind,t.subject))*(1+t.dash18::int)-t.spent18);
   select coalesce((select grid from avatar_private.campaign_maps where scene_id=sid),'square') into grid_kind;
   prevx:=t.x;prevy:=t.y;cost18:=0;clipped:=jsonb_build_array(jsonb_build_object('x',t.x,'y',t.y));
   for p in select value from jsonb_array_elements(case when v_route='[]' then jsonb_build_array(jsonb_build_object('x',xx,'y',yy)) else v_route end) loop
    dx18:=(p->>'x')::numeric-prevx;dy18:=(p->>'y')::numeric-prevy;
    len18:=5*case when grid_kind='hex' then greatest(abs(dx18-dy18/sqrt(3::numeric)),abs(2*dy18/sqrt(3::numeric)),abs(dx18+dy18/sqrt(3::numeric))) else greatest(abs(dx18),abs(dy18)) end;
    if len18=0 then continue;end if;
    if limit18 and left18<=0 then exit;end if;
    ratio18:=case when limit18 then least(1,left18/len18) else 1 end;
    xx:=round(prevx+dx18*ratio18,8);yy:=round(prevy+dy18*ratio18,8);
    cost18:=cost18+len18*ratio18;left18:=left18-len18*ratio18;
    clipped:=clipped||jsonb_build_object('x',xx,'y',yy);
    if not free18 and t.altitude18=0 then
     for obj18 in select * from avatar_private.props18 o where o.scene=sid and o.k='trap' and not o.spent and
      (point(o.x,o.y) <-> lseg(point(prevx,prevy),point(xx,yy)))<size_r+.22 for update loop
       perform avatar_private.zone_hp(cid,t,-obj18.power);
       update avatar_private.props18 set spent=true,hidden=false,rev=rev+1 where id=obj18.id;
     end loop;
     select * into gate18 from avatar_private.props18 o where o.scene=sid and o.k='gate' and not o.spent and xx>=o.x-.5 and xx<o.x+.5 and yy>=o.y-.5 and yy<o.y+.5 and not (prevx>=o.x-.5 and prevx<o.x+.5 and prevy>=o.y-.5 and prevy<o.y+.5) limit 1;
    end if;
    prevx:=xx;prevy:=yy;exit when gate18.id is not null or ratio18<1;
   end loop;
   if cost18=0 then xx:=t.x;yy:=t.y;end if;
   v_feet:=round(cost18,1);v_route:=case when v_route='[]' or jsonb_array_length(clipped)<2 then '[]'::jsonb else clipped end;
   update avatar_private.map_tokens set spent18=spent18+case when limit18 then round(cost18,4) else 0 end,x=xx,y=yy,route=v_route,feet=v_feet,revision=revision+1 where id=t.id;
   if gate18.id is not null then sid:=avatar_private.cross18(t,gate18);end if;
$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='quick177';
if strpos(src,$old$if not sc.active then$old$)=0 then raise exception 'Conflict quick177';end if;src:=replace(src,$old$if not sc.active then$old$,$new$if not avatar_private.live18(cid,sid) then$new$);
if strpos(src,$old$'rows',rows177,'effect'$old$)=0 then raise exception 'Conflict quick177';end if;src:=replace(src,$old$'rows',rows177,'effect'$old$,$new$'element',case when calc then left(args->>'element',12) else 'steel' end,'rows',rows177,'effect'$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='zone_run';
if strpos(src,$old$if sc.active then select$old$)=0 then raise exception 'Conflict zone_run';end if;src:=replace(src,$old$if sc.active then select$old$,$new$if avatar_private.live18(cid,sid) then select$new$);
if strpos(src,$old$   same:=$old$)=0 then raise exception 'Conflict zone_run';end if;src:=replace(src,$old$   same:=$old$,$new$   if abs(t.altitude18-case when (z->>'aura')::boolean then src.altitude18 else 0 end)>=(z->>'r')::numeric*5 then continue;end if;
   same:=$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='battle_action';
if strpos(src,$old$  if prev?'calc' then$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$  if prev?'calc' then$old$,$new$  for fx in select value from jsonb_array_elements(prev->'movement18') loop
   update avatar_private.map_tokens set spent18=(fx->>'spent')::numeric,dash18=(fx->>'dash')::boolean where campaign_id=cid and id=(fx->>'id')::uuid and spent18=0 and not dash18;
   if not found then raise exception 'BATTLE_CONFLICT';end if;
  end loop;
  if prev?'calc' then$new$);
if strpos(src,$old$and active and strikes<>$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$and active and strikes<>$old$,$new$and avatar_private.live18(cid,id) and strikes<>$new$);
if strpos(src,$old$where scene_id=sid175 and jsonb_array_length(effects)$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$where scene_id=sid175 and jsonb_array_length(effects)$old$,$new$where campaign_id=cid and avatar_private.live18(cid,scene_id) and jsonb_array_length(effects)$new$);
if strpos(src,$old$  select * into scene176 from avatar_private.map_scenes where campaign_id=cid and active for update;$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$  select * into scene176 from avatar_private.map_scenes where campaign_id=cid and active for update;$old$,$new$  if prev is not null then
   prev:=prev||jsonb_build_object('movement18',coalesce((select jsonb_agg(jsonb_build_object('id',mt.id,'spent',mt.spent18,'dash',mt.dash18)) from avatar_private.map_tokens mt where mt.campaign_id=cid and avatar_private.fx_unit(mt.kind,mt.subject,b.units)=b.turn_id),'[]'));
  end if;
  update avatar_private.map_tokens set spent18=0,dash18=false where campaign_id=cid and (action='battle_begin' or avatar_private.fx_unit(kind,subject,b.units)=b.turn_id);
  for scene176 in select * from avatar_private.map_scenes where campaign_id=cid and not active and avatar_private.live18(cid,id) and zones176<>'[]' for update loop
   perform avatar_private.zone_run(cid,scene176.id,'end',old175.turn_id,false);
   perform avatar_private.zone_run(cid,scene176.id,'start',b.turn_id,b.round>old175.round);
   prev:=null;
  end loop;
  if exists(select from avatar_private.members m18 join avatar_private.map_scenes s18 on s18.id=m18.floor18 where m18.campaign_id=cid and not s18.active) then prev:=null;end if;
  select * into scene176 from avatar_private.map_scenes where campaign_id=cid and active for update;$new$);
execute src;end $patch$;
