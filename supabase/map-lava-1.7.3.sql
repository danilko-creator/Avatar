do $$ begin if not exists(select from pg_proc where pronamespace='avatar_private'::regnamespace and proname='use_reserve' and md5(prosrc)='c731cbd51476ba86cd9fe8645100f4ba') then raise exception 'Unexpected reserve version';end if;end $$;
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
 lava_tier int;lava_range numeric;
begin
 select * into tok from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
 if not found or not (gm and tok.kind='npc' or not gm and tok.kind='player' and tok.subject=me::text and tok.layer<>'gm') then raise exception 'ACCESS_DENIED';end if;
 perform 1 from public.avatar_character_sheets where owner=me for update;
 h:=avatar_private.map_subject(cid,tok.kind,tok.subject);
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
     ((item->>'x')::numeric-tok.x)^2+((item->>'y')::numeric-tok.y)^2>coalesce(lava_range*lava_range,1600)+0.00001 then raise exception 'RESERVE_LIMIT';end if;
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
