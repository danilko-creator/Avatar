-- 1.5 tactical tools. Map conditions are visual markers; combat mechanics remain in the battle system.
alter table avatar_private.map_tokens drop constraint map_tokens_kind_check;
alter table avatar_private.map_tokens add constraint map_tokens_kind_check check(kind in ('player','npc','companion'));
alter table avatar_private.map_tokens add column effects jsonb not null default '[]',add column route jsonb not null default '[]',add column feet numeric not null default 0;
create table avatar_private.map_drawings(id uuid primary key default gen_random_uuid(),campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,author uuid not null,kind text not null,points jsonb not null,color text not null,closed boolean not null default false,created_at timestamptz not null default now());
alter table avatar_private.map_drawings enable row level security;
revoke all on avatar_private.map_drawings from public,anon,authenticated;
create function avatar_private.map_validate_points(pts jsonb,minimum integer,maximum integer) returns void language plpgsql immutable security invoker set search_path='' as $$
declare p jsonb;
begin
 if jsonb_typeof(pts) is distinct from 'array' or jsonb_array_length(pts) not between minimum and maximum or octet_length(pts::text)>50000 then raise exception 'INVALID_DRAWING';end if;
 for p in select value from jsonb_array_elements(pts) loop
  if jsonb_typeof(p) is distinct from 'object' or (p-'x'-'y')<>'{}'::jsonb then raise exception 'INVALID_DRAWING';end if;
  perform avatar_private.map_coord(p->'x',-5000,5000);perform avatar_private.map_coord(p->'y',-5000,5000);
 end loop;
end $$;
revoke all on function avatar_private.map_validate_points(jsonb,integer,integer) from public,anon,authenticated;
create or replace function avatar_private.map_subject(cid uuid,kind text,subject text) returns jsonb language sql stable security invoker set search_path='' as $$
 select case when kind='player' then (
  select j.value from avatar_private.members m join avatar_private.campaigns c on c.id=m.campaign_id
  join public.avatar_character_sheets s on s.owner=m.user_id
  cross join lateral jsonb_array_elements(s.characters) j
  where m.campaign_id=cid and m.user_id::text=subject and m.status='approved' and m.user_id<>c.owner and j.value->>'id'=m.character_id and coalesce(j.value->>'recordKind','player')='player' limit 1
 ) when kind='npc' then avatar_private.battle_npc_record(cid,subject) when kind='companion' then (select j from jsonb_array_elements(coalesce(avatar_private.map_subject(cid,'player',split_part(subject,':',1))->'companions','[]')) j where j->>'id'=substring(subject from 38) limit 1) else null end
$$;
create or replace function avatar_private.map_view(cid uuid,me uuid,gm boolean,known_image text) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare m avatar_private.campaign_maps%rowtype; t avatar_private.map_tokens%rowtype; h jsonb; cfg avatar_private.campaign_npcs%rowtype; result jsonb:='[]'; v jsonb; visible boolean; stats jsonb; own boolean;
begin
 select * into m from avatar_private.campaign_maps where campaign_id=cid;
 for t in select * from avatar_private.map_tokens where campaign_id=cid order by id loop
  h:=avatar_private.map_subject(cid,t.kind,t.subject);if h is null then continue;end if;
  own:=t.kind='player' and t.subject=me::text or t.kind='companion' and split_part(t.subject,':',1)=me::text;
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
  result:=result||jsonb_build_array(v||jsonb_build_object('id',t.id,'kind',t.kind,'subject',case when gm or t.kind='player' or own then t.subject end,'x',t.x,'y',t.y,'revision',t.revision,'movable',gm or own,'route',t.route,'feet',t.feet));
 end loop;
 v:=jsonb_build_object('grid',coalesce(m.grid,'square'),'revision',coalesce(m.revision,0),'image_version',coalesce(m.image_version,0),'image_x',coalesce(m.image_x,0),'image_y',coalesce(m.image_y,0),'image_w',coalesce(m.image_w,20),'image_h',coalesce(m.image_h,15),'tokens',result,'drawings',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'points',d.points,'color',d.color,'closed',d.closed,'editable',gm or d.author=me) order by d.created_at,d.id) from avatar_private.map_drawings d where d.campaign_id=cid),'[]'));
 if known_image is distinct from coalesce(m.image_version,0)::text then v:=v||jsonb_build_object('image',coalesce(m.image,''));end if;
 return v;
end $$;
create or replace function avatar_private.map_action(cid uuid,me uuid,gm boolean,archived boolean,action text,args jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare m avatar_private.campaign_maps%rowtype;t avatar_private.map_tokens%rowtype; k text; s text; pic text; xx numeric; yy numeric; pts jsonb; p jsonb; col text; eff jsonb; v_route jsonb; v_feet numeric; grid_kind text;
begin
 if action='map_view' then return avatar_private.map_view(cid,me,gm,args->>'image_version');end if;
 if archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if action='map_place' then
  k:=coalesce(args->>'kind','player');s:=args->>'subject';
  if not gm and not ((k='player' and s=me::text) or (k='companion' and split_part(s,':',1)=me::text)) then raise exception 'ACCESS_DENIED';end if;
  if k not in ('player','npc','companion') or s is null or avatar_private.map_subject(cid,k,s) is null then raise exception 'INVALID_MAP_TOKEN';end if;
  xx:=avatar_private.map_coord(args->'x',-5000,5000);yy:=avatar_private.map_coord(args->'y',-5000,5000);
  if (select count(*) from avatar_private.map_tokens where campaign_id=cid)>=200 then raise exception 'MAP_LIMIT';end if;
  insert into avatar_private.map_tokens(campaign_id,kind,subject,x,y) values(cid,k,s,xx,yy)
  on conflict(campaign_id,kind,subject) do nothing;
 elsif action in ('map_move','map_remove') then
  select * into t from avatar_private.map_tokens where campaign_id=cid and id=(args->>'token_id')::uuid for update;
  if not found or (not gm and not ((t.kind='player' and t.subject=me::text) or (t.kind='companion' and split_part(t.subject,':',1)=me::text))) then raise exception 'ACCESS_DENIED';end if;
  if (args->>'revision')::bigint is distinct from t.revision then raise exception 'MAP_CONFLICT';end if;
  if action='map_remove' then delete from avatar_private.map_tokens where id=t.id;
  else
   xx:=avatar_private.map_coord(args->'x',-5000,5000);yy:=avatar_private.map_coord(args->'y',-5000,5000);v_route:=coalesce(args->'route','[]');v_feet:=0;
   if v_route<>'[]'::jsonb then
    perform avatar_private.map_validate_points(v_route,2,300);
    if abs((v_route->0->>'x')::numeric-t.x)>.001 or abs((v_route->0->>'y')::numeric-t.y)>.001 or abs((v_route->-1->>'x')::numeric-xx)>.001 or abs((v_route->-1->>'y')::numeric-yy)>.001 then raise exception 'INVALID_MAP_ROUTE';end if;
    select coalesce((select grid from avatar_private.campaign_maps where campaign_id=cid),'square') into grid_kind;
    select coalesce(sum(case when grid_kind='hex' then greatest(abs(dx-dy/sqrt(3::numeric)),abs(2*dy/sqrt(3::numeric)),abs(dx+dy/sqrt(3::numeric))) else greatest(abs(dx),abs(dy)) end)*5,0) into v_feet from (select (j->>'x')::numeric-lag((j->>'x')::numeric) over(order by ord) dx,(j->>'y')::numeric-lag((j->>'y')::numeric) over(order by ord) dy from jsonb_array_elements(v_route) with ordinality x(j,ord)) a;
    v_feet:=round(v_feet,1);
   end if;
   update avatar_private.map_tokens set x=xx,y=yy,route=v_route,feet=v_feet,revision=revision+1 where id=t.id;
  end if;
 elsif action='map_effects' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  select * into t from avatar_private.map_tokens where campaign_id=cid and id=(args->>'token_id')::uuid for update;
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
  if (select count(*) from avatar_private.map_drawings where campaign_id=cid)>=300 then raise exception 'MAP_LIMIT';end if;
  insert into avatar_private.map_drawings(campaign_id,author,kind,points,color,closed) values(cid,me,k,pts,col,coalesce(args->'closed'='true',false));
 elsif action='map_erase' then
  delete from avatar_private.map_drawings where campaign_id=cid and id=(args->>'drawing_id')::uuid and (gm or author=me);
  if not found then raise exception 'ACCESS_DENIED';end if;
 elsif action in ('map_grid','map_image','map_image_transform') then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  insert into avatar_private.campaign_maps(campaign_id) values(cid) on conflict do nothing;
  select * into m from avatar_private.campaign_maps where campaign_id=cid for update;
  if (args->>'revision')::bigint is distinct from m.revision then raise exception 'MAP_CONFLICT';end if;
  if action='map_grid' then
   if coalesce(args->>'grid','') not in ('square','hex') then raise exception 'INVALID_MAP_GRID';end if;
   update avatar_private.campaign_maps set grid=args->>'grid',revision=revision+1 where campaign_id=cid;
  elsif action='map_image' then
   pic:=args->>'image';
   if pic is null or length(pic)>2200000 or (pic<>'' and pic !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$') then raise exception 'INVALID_MAP_IMAGE';end if;
   update avatar_private.campaign_maps set image=pic,image_version=image_version+1,revision=revision+1,
    image_x=avatar_private.map_coord(args->'x',-5000,5000),image_y=avatar_private.map_coord(args->'y',-5000,5000),
    image_w=avatar_private.map_coord(args->'w',0.25,1000),image_h=avatar_private.map_coord(args->'h',0.25,1000) where campaign_id=cid;
  else
   if m.image='' then raise exception 'INVALID_MAP_IMAGE';end if;
   update avatar_private.campaign_maps set revision=revision+1,image_x=avatar_private.map_coord(args->'x',-5000,5000),image_y=avatar_private.map_coord(args->'y',-5000,5000),image_w=avatar_private.map_coord(args->'w',0.25,1000),image_h=avatar_private.map_coord(args->'h',0.25,1000) where campaign_id=cid;
  end if;
 else raise exception 'ACCESS_DENIED';end if;
 perform avatar_private.combat_signal(cid);
 return avatar_private.map_view(cid,me,gm,args->>'image_version');
end $$;
revoke all on function avatar_private.map_coord(jsonb,numeric,numeric),avatar_private.map_subject(uuid,text,text),avatar_private.map_view(uuid,uuid,boolean,text),avatar_private.map_action(uuid,uuid,boolean,boolean,text,jsonb) from public,anon,authenticated;
