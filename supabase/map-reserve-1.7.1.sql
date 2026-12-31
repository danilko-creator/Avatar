create table avatar_private.reserve_events(
 scene_id uuid not null references avatar_private.map_scenes(id) on delete cascade,
 id bigint generated always as identity primary key,
 report jsonb not null
);
create index reserve_by_scene on avatar_private.reserve_events(scene_id,id desc);
alter table avatar_private.reserve_events enable row level security;
revoke all on avatar_private.reserve_events from public,anon,authenticated;

create function avatar_private.reserve_profile(h jsonb) returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_object('id',h->'id','classId',h->'classId','level',h->'level','mainSub',h->'mainSub','secondSub',h->'secondSub','stats',h->'stats','resource',h->'resource','calcState',
 (select coalesce(jsonb_object_agg(k,v),'{}') from jsonb_each(case when jsonb_typeof(h->'calcState')='object' then h->'calcState' else '{}' end) t(k,v)
 where k in ('classId','moonSpent','used','discountUsed','fanUsed','phase','cold','reserveVersion')))
$$;
revoke all on function avatar_private.reserve_profile(jsonb) from public,anon,authenticated;

create function avatar_private.use_reserve(cid uuid,sid uuid,me uuid,gm boolean,args jsonb) returns void language plpgsql set search_path='' as $$
declare
 tok avatar_private.map_tokens%rowtype; h jsonb; prof jsonb; st jsonb; el text; lvl int; arch text; second_arch text;
 bill int; heat int; extra int:=0; boost int:=0; used int; capacity int; pool int; lunar int:=0; spent int; discount int:=0;
 tech text:=args->>'tech'; a jsonb:=args->'params'; qty int; power int; frost int; pressure int:=0; fan boolean:=false;
 summary jsonb:=args->'report'; targets jsonb:='[]'; spared jsonb:='[]'; item jsonb; shown jsonb; lookup jsonb; label text; tag text; nrow int; seen text[]:='{}';
begin
 select * into tok from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
 if not found or not (gm and tok.kind='npc' or not gm and tok.kind='player' and tok.subject=me::text and tok.layer<>'gm') then raise exception 'ACCESS_DENIED';end if;
 perform 1 from public.avatar_character_sheets where owner=me for update;
 h:=avatar_private.map_subject(cid,tok.kind,tok.subject);
 if h is null or (gm and h->>'recordKind' is distinct from 'detailed') or coalesce(h->>'classId','') not in ('water','earth','air','fire') then raise exception 'ACCESS_DENIED';end if;
 prof:=avatar_private.reserve_profile(h);
 if args->'expected' is distinct from prof or tok.revision is distinct from (args->>'revision')::bigint then raise exception 'RESERVE_CONFLICT';end if;
 el:=h->>'classId'; lvl:=coalesce((h->>'level')::int,0);
 if lvl not between 1 and 20 or jsonb_typeof(h->'resource') is distinct from 'number' then raise exception 'RESERVE_LIMIT';end if;
 st:=case when h->'calcState'->>'classId'=el then h->'calcState' else jsonb_build_object('classId',el) end;
 pool:=(h->>'resource')::int;
 if args->'turn'='true'::jsonb then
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
  if jsonb_typeof(summary) is distinct from 'object' or octet_length(summary::text)>4096 or jsonb_typeof(summary->'ds') is distinct from 'array' or jsonb_array_length(summary->'ds')>10 then raise exception 'RESERVE_LIMIT';end if;
  for item in select value from jsonb_array_elements(summary->'ds') loop
   if coalesce((item->>'count')::int,0) not between 1 and 35 or coalesce((item->>'die')::int,0) not in (4,6,8,10,12) then raise exception 'RESERVE_LIMIT';end if;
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
  if (tech<>'firezone' and jsonb_array_length(targets)=0) or (tech='attack' and jsonb_array_length(targets)<>1) then raise exception 'RESERVE_CONFLICT';end if;
  insert into avatar_private.reserve_events(scene_id,report) values(sid,(summary-'roll')||jsonb_build_object('actor',h->>'name','cost',bill,'targets',targets,'skipped',spared,'created',now(),'single',tech='attack','wave',tech='move','zone',tech='firezone'));
  delete from avatar_private.reserve_events where scene_id=sid and id in (select id from avatar_private.reserve_events where scene_id=sid order by id desc offset 100);
 end if;
 st:=st||jsonb_build_object('reserveVersion',gen_random_uuid());
 select ord::int-1 into strict nrow from public.avatar_character_sheets sh cross join lateral jsonb_array_elements(sh.characters) with ordinality it(j,ord) where sh.owner=me and j->>'id'=h->>'id';
 update public.avatar_character_sheets set characters=jsonb_set(characters,array[nrow::text],h||jsonb_build_object('resource',pool,'calcState',st)) where owner=me;
 perform avatar_private.combat_signal(cid);
end $$;
revoke all on function avatar_private.use_reserve(uuid,uuid,uuid,boolean,jsonb) from public,anon,authenticated;
do $apply$
declare src text;
begin
 select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_scene_view' and md5(prosrc)='09d3f7d4f89ecb2a37e547cdfc99fa53';
 src:=replace(src,'  result:=result||jsonb_build_array(v||jsonb_build_object(',$insert$
  if ((gm and t.kind='npc' and h->>'recordKind'='detailed') or (not gm and own and t.kind='player' and me=auth.uid()))
    and h->>'classId' in ('water','earth','air','fire') and jsonb_typeof(h->'resource')='number' then
   v:=v||jsonb_build_object('reserve',avatar_private.reserve_profile(h));
  end if;
  result:=result||jsonb_build_array(v||jsonb_build_object($insert$);
 if strpos(src,'reserve_profile')=0 then raise exception 'Unexpected projection';end if;execute src;
 select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action' and md5(prosrc)='b39167b61b39308d348397642b1f29a2';
 src:=replace(src,' if archived then raise exception',$insert$
 if action='map_reserve_log' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  return coalesce((select jsonb_agg(ev.report order by ev.id desc) from avatar_private.reserve_events ev where ev.scene_id=sid),'[]'::jsonb);
 end if;
 if archived then raise exception$insert$);
 src:=replace(src,' if action=''map_lighting_settings'' then',$insert$
 if action='map_reserve' then
  perform avatar_private.use_reserve(cid,sid,me,gm,args);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action='map_lighting_settings' then$insert$);
 if strpos(src,'use_reserve')=0 or strpos(src,'map_reserve_log')=0 then raise exception 'Unexpected map action';end if;execute src;
end $apply$;
