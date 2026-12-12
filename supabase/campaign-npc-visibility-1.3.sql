-- Campaign NPC disclosure is per campaign and references the GM's original NPC sheet.
create table avatar_private.campaign_npcs (
 id uuid primary key default gen_random_uuid(),
 campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 npc_id text not null,
 visible boolean not null default false,
 fields text[] not null default '{}'::text[],
 facts jsonb not null default '[]'::jsonb,
 unique(campaign_id,npc_id)
);
alter table avatar_private.campaign_npcs enable row level security;
revoke all on avatar_private.campaign_npcs from public,anon,authenticated;
create function avatar_private.npc_public(public_id uuid,npc jsonb,fields text[],facts jsonb) returns jsonb
language plpgsql stable security invoker set search_path='' as $$
declare result jsonb:=jsonb_build_object('id',public_id); k text; v jsonb; con numeric; hit numeric; lvl numeric; bonus numeric; mh numeric;
begin
 foreach k in array fields loop
  v:=null;
  case k
   when 'name' then v:=npc->'name';
   when 'portrait' then v:=npc->'portrait';
   when 'appearance' then v:=case when npc->>'recordKind'='simple' then npc->'description' else npc->'appearance' end;
   when 'nation' then v:=npc->'nation';
   when 'occupation' then v:=case when npc->>'recordKind'='simple' then npc->'occupation' else npc->'background' end;
   when 'location' then v:=npc->'location';
   when 'attitude' then v:=npc->'attitude';
   when 'class' then if npc->>'recordKind'='detailed' then v:=npc->'classId';end if;
   when 'level' then if npc->>'recordKind'='detailed' then v:=npc->'level';end if;
   when 'health' then
    if npc->>'recordKind'='simple' then
     mh:=case when jsonb_typeof(npc->'maxHp')='number' then greatest(1,(npc->>'maxHp')::numeric) else null end;
    else
     hit:=case when npc->>'classId' in ('earth','martial') then 10 else 8 end;
     con:=case when jsonb_typeof(npc#>'{stats,con}')='number' then floor((greatest(1,least(30,(npc#>>'{stats,con}')::numeric))-10)/2) else 0 end;
     lvl:=case when jsonb_typeof(npc->'level')='number' then greatest(1,least(20,(npc->>'level')::numeric)) else 1 end;
     bonus:=case when jsonb_typeof(npc->'hpBonus')='number' then (npc->>'hpBonus')::numeric else 0 end;
     mh:=greatest(1,hit+con+(lvl-1)*greatest(1,hit/2+1+con)+bonus);
    end if;
    v:=jsonb_build_object('hp',case when jsonb_typeof(npc->'hp')='number' then greatest(0,least(mh,(npc->>'hp')::numeric)) else mh end,'max',mh);
   else null;
  end case;
  if v is not null then result:=result||jsonb_build_object(k,v);end if;
 end loop;
 return result||jsonb_build_object('facts',coalesce((select jsonb_agg(jsonb_build_object('title',j->>'title','text',j->>'text') order by ord) from jsonb_array_elements(facts) with ordinality a(j,ord) where j->'visible'='true'::jsonb),'[]'::jsonb));
end $$;
revoke all on function avatar_private.npc_public(uuid,jsonb,text[],jsonb) from public,anon,authenticated;
create or replace function avatar_private.campaign_action(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); camp avatar_private.campaigns%rowtype; member avatar_private.members%rowtype;
 other avatar_private.members%rowtype; trade avatar_private.trades%rowtype; cid uuid; gm boolean; label text;
 src jsonb; dst jsonb; hero jsonb; target jsonb; item jsonb; newinv jsonb; q integer; xp integer; gold integer; i text;
 assignees uuid[]; quest_scope text;
 npc_fields text[]; npc_facts jsonb; npc_visible boolean;
begin
 if me is null then raise exception 'AUTH_REQUIRED'; end if;
 args:=coalesce(args,'{}'::jsonb);
 if action='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'archived',c.archived,'role',case when c.owner=me then 'master' else 'player' end,'status',m.status) order by c.created_at desc) from avatar_private.members m join avatar_private.campaigns c on c.id=m.campaign_id where m.user_id=me),'[]');
 elsif action='create' then
  insert into avatar_private.campaigns(owner,name,description) values(me,trim(args->>'name'),left(coalesce(args->>'description',''),20000)) returning * into camp;
  select left(coalesce(nullif(raw_user_meta_data->>'name',''),'Игрок'),80) into label from auth.users where id=me;
  insert into avatar_private.members values(camp.id,me,coalesce(label,'Мастер'),'approved',null);
  return jsonb_build_object('id',camp.id);
 elsif action='join' then
  select * into camp from avatar_private.campaigns where code=upper(trim(args->>'code')) and not archived for update;
  if not found then raise exception 'CAMPAIGN_NOT_FOUND';end if;
  select left(coalesce(nullif(raw_user_meta_data->>'name',''),'Игрок'),80) into label from auth.users where id=me;
  insert into avatar_private.members values(camp.id,me,coalesce(label,'Игрок'),'pending',null) on conflict do nothing;
  return jsonb_build_object('id',camp.id);
 end if;
 cid:=(args->>'id')::uuid;
 select * into camp from avatar_private.campaigns where id=cid for update;
 if not found then raise exception 'CAMPAIGN_NOT_FOUND';end if;
 select * into member from avatar_private.members where campaign_id=cid and user_id=me and status='approved';
 if not found then raise exception 'ACCESS_DENIED';end if;
 gm:=camp.owner=me;
 if action='view' then
  return jsonb_build_object('id',cid,'name',camp.name,'description',camp.description,'archived',camp.archived,'master',gm,'code',case when gm then camp.code end,
   'members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'label',m.label,'status',m.status,'character_id',m.character_id,'self',m.user_id=me,
    'hero',case when j.value is null then null when gm or m.user_id=me then j.value else jsonb_build_object('id',j.value->>'id','name',j.value->>'name','classId',j.value->>'classId','level',j.value->'level','mainSub',j.value->>'mainSub','secondSub',j.value->>'secondSub','appearance',j.value->>'appearance','portrait',j.value->>'portrait') end))
    from avatar_private.members m left join public.avatar_character_sheets s on s.owner=m.user_id left join lateral (select value from jsonb_array_elements(coalesce(s.characters,'[]')) where value->>'id'=m.character_id limit 1) j on true where m.campaign_id=cid and (gm or m.status='approved')),'[]'),
   'npcs',coalesce((select jsonb_agg(case when gm then jsonb_build_object('id',n.id,'npc_id',n.npc_id,'visible',n.visible,'fields',n.fields,'facts',n.facts) else avatar_private.npc_public(n.id,j.value,n.fields,n.facts) end order by n.id) from avatar_private.campaign_npcs n join public.avatar_character_sheets sh on sh.owner=camp.owner join lateral (select value from jsonb_array_elements(sh.characters) where value->>'id'=n.npc_id and value->>'recordKind' in ('simple','detailed') limit 1) j on true where n.campaign_id=cid and (gm or n.visible)),'[]'::jsonb),
   'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc) from avatar_private.records r where r.campaign_id=cid and (case when r.kind='quests' then gm or me=any(r.assigned_users) else r.visibility='public' or r.author=me end)),'[]'),
   'trades',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at desc) from avatar_private.trades t where t.campaign_id=cid and (gm or me in(t.sender,t.recipient))),'[]'),
   'history',coalesce((select jsonb_agg(to_jsonb(a) order by a.id desc) from (select * from avatar_private.activity where campaign_id=cid order by id desc limit 100) a),'[]'));
 end if;
 if action in ('sheet_read','sheet_update') then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=camp.owner or (not gm and other.user_id<>me) then raise exception 'ACCESS_DENIED';end if;
  if action='sheet_update' and camp.archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
  select characters into src from public.avatar_character_sheets where owner=other.user_id for update;
  select j into hero from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=other.character_id and coalesce(j->>'recordKind','player')='player';
  if hero is null then raise exception 'INVALID_CHARACTER';end if;
  if action='sheet_read' then return hero;end if;
  if hero is distinct from args->'expected' then raise exception 'SHEET_CONFLICT';end if;
  target:=args->'replacement';
  if jsonb_typeof(target) is distinct from 'object' or target->>'id' is distinct from other.character_id
   or coalesce(target->>'recordKind','player')<>'player' or octet_length(target::text)>4000000
   or jsonb_typeof(target->'stats') is distinct from 'object' or jsonb_typeof(target->'skills') is distinct from 'object'
   or jsonb_typeof(target->'inventory') is distinct from 'array' or jsonb_typeof(target->'custom') is distinct from 'array'
   or jsonb_typeof(target->'name') is distinct from 'string' or jsonb_typeof(target->'level') is distinct from 'number'
   or jsonb_typeof(target->'hp') is distinct from 'number' or jsonb_typeof(target->'resource') is distinct from 'number'
   or target->>'classId' not in ('water','earth','fire','air','martial','avatar') then raise exception 'INVALID_CHARACTER';end if;
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then target else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=other.user_id;
  return target;
 end if;
 if action='archive' and gm then update avatar_private.campaigns set archived=not archived where id=cid;return '{}'::jsonb;end if;
 if camp.archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if action in ('approve','deny') and gm then
  if action='approve' then update avatar_private.members set status='approved' where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='pending';
  else delete from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='pending';end if;
 elsif action='bind' and not gm then
  select characters into src from public.avatar_character_sheets where owner=me for update;
  if member.character_id is not null then raise exception 'CHARACTER_ALREADY_BOUND';end if;
  i:=args->>'character_id';
  if not exists(select 1 from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=i and coalesce(j->>'recordKind','player')='player') then raise exception 'INVALID_CHARACTER';end if;
  update avatar_private.members set character_id=i where campaign_id=cid and user_id=me;
 elsif action='npc_config' and gm then
  i:=args->>'npc_id';
  if i is null or length(i)>100 then raise exception 'INVALID_NPC';end if;
  select characters into src from public.avatar_character_sheets where owner=me for update;
  if not exists(select 1 from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=i and j->>'recordKind' in ('simple','detailed')) then raise exception 'INVALID_NPC';end if;
  if jsonb_typeof(args->'visible') is distinct from 'boolean' or jsonb_typeof(args->'fields') is distinct from 'array' or jsonb_typeof(args->'facts') is distinct from 'array' then raise exception 'INVALID_NPC_CONFIG';end if;
  if jsonb_array_length(args->'fields')>10 or jsonb_array_length(args->'facts')>100 then raise exception 'INVALID_NPC_CONFIG';end if;
  npc_visible:=(args->>'visible')::boolean;
  select coalesce(array_agg(distinct value order by value),'{}'::text[]) into npc_fields from jsonb_array_elements_text(args->'fields');
  if exists(select 1 from unnest(npc_fields) f where f is null or f not in ('name','portrait','health','class','level','appearance','nation','occupation','location','attitude')) then raise exception 'INVALID_NPC_CONFIG';end if;
  if exists(select 1 from jsonb_array_elements(args->'facts') j where jsonb_typeof(j) is distinct from 'object' or jsonb_typeof(j->'title') is distinct from 'string' or jsonb_typeof(j->'text') is distinct from 'string' or jsonb_typeof(j->'visible') is distinct from 'boolean' or length(trim(j->>'title')) not between 1 and 160 or length(j->>'text')>20000) then raise exception 'INVALID_NPC_CONFIG';end if;
  select coalesce(jsonb_agg(jsonb_build_object('title',trim(j->>'title'),'text',j->>'text','visible',(j->>'visible')::boolean) order by ord),'[]'::jsonb) into npc_facts from jsonb_array_elements(args->'facts') with ordinality a(j,ord);
  insert into avatar_private.campaign_npcs(campaign_id,npc_id,visible,fields,facts) values(cid,i,npc_visible,npc_fields,npc_facts)
  on conflict(campaign_id,npc_id) do update set visible=excluded.visible,fields=excluded.fields,facts=excluded.facts;
 elsif action='npc_legacy_visibility' and gm then
  if args->>'visibility' is null or args->>'visibility' not in ('public','private') then raise exception 'INVALID_NPC_CONFIG';end if;
  update avatar_private.records set visibility=args->>'visibility' where campaign_id=cid and kind='npcs' and id=(args->>'record_id')::uuid and author=me;
  if not found then raise exception 'INVALID_NPC';end if;
 elsif action='npc_unlink' and gm then
  delete from avatar_private.campaign_npcs where campaign_id=cid and npc_id=args->>'npc_id';
 elsif action in ('quest_create','quest_assign') and gm then
  quest_scope:=args->>'scope';
  if quest_scope='all' then
   select coalesce(array_agg(m.user_id order by m.user_id),'{}'::uuid[]) into assignees from avatar_private.members m where m.campaign_id=cid and m.status='approved' and m.user_id<>camp.owner;
  elsif quest_scope='selected' then
   if jsonb_typeof(args->'assignees') is distinct from 'array' or jsonb_array_length(args->'assignees') not between 1 and 500 then raise exception 'INVALID_ASSIGNEES';end if;
   select array_agg(distinct value::uuid order by value::uuid) into assignees from jsonb_array_elements_text(args->'assignees');
   if exists(select 1 from unnest(assignees) a(user_id) where a.user_id is null or a.user_id=camp.owner or not exists(select 1 from avatar_private.members m where m.campaign_id=cid and m.user_id=a.user_id and m.status='approved')) then raise exception 'INVALID_ASSIGNEES';end if;
  elsif quest_scope='private' then assignees:='{}'::uuid[];
  else raise exception 'INVALID_ASSIGNEES';
  end if;
  if quest_scope<>'private' and cardinality(assignees)=0 then raise exception 'INVALID_ASSIGNEES';end if;
  if action='quest_create' then
   insert into avatar_private.records(campaign_id,author,kind,name,description,visibility,assigned_users)
   values(cid,me,'quests',trim(args->>'name'),left(coalesce(args->>'description',''),20000),case when quest_scope='private' then 'private' else 'public' end,assignees);
  else
   update avatar_private.records set assigned_users=assignees,visibility=case when quest_scope='private' then 'private' else 'public' end where id=(args->>'record_id')::uuid and campaign_id=cid and kind='quests' and author=me;
   if not found then raise exception 'INVALID_QUEST';end if;
  end if;
 elsif action='record' and (gm or args->>'kind'='notes') and args->>'kind'<>'quests' then
  insert into avatar_private.records(campaign_id,author,kind,name,description,visibility) values(cid,me,args->>'kind',trim(args->>'name'),left(coalesce(args->>'description',''),20000),args->>'visibility');
 elsif action='finish' then
  update avatar_private.records set status='done' where id=(args->>'record_id')::uuid and campaign_id=cid and author=me and (kind<>'quests' or gm);
 elsif action='reward' and gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found then raise exception 'INVALID_CHARACTER';end if;
  xp:=(args->>'xp')::integer;gold:=(args->>'gold')::integer;
  if xp is null or gold is null or xp not between 0 and 1000000 or gold not between 0 and 1000000 then raise exception 'INVALID_REWARD';end if;
  select characters into src from public.avatar_character_sheets where owner=other.user_id for update;
  select j into hero from jsonb_array_elements(src) j where j->>'id'=other.character_id;
  if hero is null then raise exception 'INVALID_CHARACTER';end if;
  hero:=hero||jsonb_build_object('xp',coalesce((hero->>'xp')::numeric,0)+xp,'gold',coalesce((hero->>'gold')::numeric,0)+gold);
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then hero else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=other.user_id;
  insert into avatar_private.activity(campaign_id,message) values(cid,coalesce(hero->>'name','Герой')||': +'||xp||' XP, +'||gold||' монет');
 elsif action='grant_item' and gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=camp.owner then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;
  if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  if (args->>'request_id') is null then raise exception 'INVALID_REQUEST';end if;
  if exists(select 1 from avatar_private.item_grants where campaign_id=cid and request_id=(args->>'request_id')::uuid) then
   if exists(select 1 from avatar_private.item_grants where campaign_id=cid and request_id=(args->>'request_id')::uuid and recipient=other.user_id and item_id=args->>'item_id' and quantity=q) then return '{}'::jsonb;end if;
   raise exception 'INVALID_REQUEST';
  end if;
  perform 1 from public.avatar_character_sheets where owner in(me,other.user_id) order by owner for update;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into item from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=args->>'item_id' and j->>'recordKind'='items';
  if item is null then raise exception 'INVALID_ITEM';end if;
  select characters into dst from public.avatar_character_sheets where owner=other.user_id;
  select j into target from jsonb_array_elements(coalesce(dst,'[]')) j where j->>'id'=other.character_id and coalesce(j->>'recordKind','player')='player';
  if target is null then raise exception 'INVALID_CHARACTER';end if;
  if nullif(item->>'bookItemId','') is not null then
   newinv:=jsonb_build_object('id',gen_random_uuid()::text,'itemId',item->>'bookItemId','name',coalesce(item->>'name','Предмет'),'qty',q);
  else
   -- Only canonical public item fields; private GM notes and unknown keys never leave the source.
   newinv:=jsonb_build_object('id',gen_random_uuid()::text,'itemId',null,'name',coalesce(item->>'name','Предмет'),'qty',q,'customDefinition',
    (select coalesce(jsonb_object_agg(k,v),'{}'::jsonb) from jsonb_each(item) a(k,v) where k=any(array['id','recordKind','name','category','rarity','weight','price','attune','charges','damage','armor','properties','description','effect','source'])));
  end if;
  target:=jsonb_set(target,'{inventory}',coalesce(target->'inventory','[]')||jsonb_build_array(newinv),true);
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then target else j end order by ord) from jsonb_array_elements(dst) with ordinality a(j,ord)) where owner=other.user_id;
  insert into avatar_private.item_grants values(cid,(args->>'request_id')::uuid,other.user_id,item->>'id',q);
  insert into avatar_private.activity(campaign_id,message) values(cid,'Мастер выдал: '||coalesce(item->>'name','Предмет')||' ×'||q||' → '||coalesce(target->>'name','Герой'));
 elsif action='offer_gold' and not gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=me or member.character_id is null then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into hero from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=member.character_id;
  if hero is null or coalesce((hero->>'gold')::numeric,0)<q then raise exception 'INSUFFICIENT_GOLD';end if;
  insert into avatar_private.trades(campaign_id,sender,recipient,source_id,target_id,item_id,item_name,quantity,transfer_kind) values(cid,me,other.user_id,member.character_id,other.character_id,'','Золотые монеты',q,'gold');
 elsif action='offer' and not gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=me or member.character_id is null then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into hero from jsonb_array_elements(src) j where j->>'id'=member.character_id;
  select j into item from jsonb_array_elements(coalesce(hero->'inventory','[]')) j where j->>'id'=args->>'item_id';
  if item is null or coalesce((item->>'qty')::integer,0)<q then raise exception 'INSUFFICIENT_ITEMS';end if;
  insert into avatar_private.trades(campaign_id,sender,recipient,source_id,target_id,item_id,item_name,quantity) values(cid,me,other.user_id,member.character_id,other.character_id,item->>'id',coalesce(item->>'name','Предмет'),q);
 elsif action in ('accept','cancel') then
  select * into trade from avatar_private.trades where id=(args->>'trade_id')::uuid and campaign_id=cid and status='pending' for update;
  if not found or me not in(trade.sender,trade.recipient) then raise exception 'TRADE_UNAVAILABLE';end if;
  if action='cancel' then update avatar_private.trades set status='cancelled' where id=trade.id;
  else
   if me<>trade.recipient then raise exception 'ACCESS_DENIED';end if;
   if not exists(select 1 from avatar_private.members where campaign_id=cid and user_id=trade.sender and character_id=trade.source_id and status='approved') or member.character_id is distinct from trade.target_id then raise exception 'INVALID_CHARACTER';end if;
   perform 1 from public.avatar_character_sheets where owner in(trade.sender,trade.recipient) order by owner for update;
   select characters into src from public.avatar_character_sheets where owner=trade.sender;
   select characters into dst from public.avatar_character_sheets where owner=trade.recipient;
   select j into hero from jsonb_array_elements(src) j where j->>'id'=trade.source_id;
   select j into target from jsonb_array_elements(dst) j where j->>'id'=trade.target_id;
   if trade.transfer_kind='gold' then
    if hero is null or target is null or coalesce((hero->>'gold')::numeric,0)<trade.quantity then raise exception 'INSUFFICIENT_GOLD';end if;
    hero:=jsonb_set(hero,'{gold}',to_jsonb(coalesce((hero->>'gold')::numeric,0)-trade.quantity),true);
    target:=jsonb_set(target,'{gold}',to_jsonb(coalesce((target->>'gold')::numeric,0)+trade.quantity),true);
   else
   select j into item from jsonb_array_elements(coalesce(hero->'inventory','[]')) j where j->>'id'=trade.item_id;
   if target is null or item is null or coalesce((item->>'qty')::integer,0)<trade.quantity then raise exception 'INSUFFICIENT_ITEMS';end if;
   newinv:=coalesce((select jsonb_agg(case when j->>'id'=trade.item_id then j||jsonb_build_object('qty',(j->>'qty')::integer-trade.quantity) else j end order by ord) from jsonb_array_elements(hero->'inventory') with ordinality a(j,ord) where j->>'id'<>trade.item_id or (j->>'qty')::integer>trade.quantity),'[]');
   hero:=jsonb_set(hero,'{inventory}',newinv);
   target:=jsonb_set(target,'{inventory}',coalesce(target->'inventory','[]')||jsonb_build_array(item||jsonb_build_object('id',gen_random_uuid()::text,'qty',trade.quantity)),true);
   end if;
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.source_id then hero else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=trade.sender;
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.target_id then target else j end order by ord) from jsonb_array_elements(dst) with ordinality a(j,ord)) where owner=trade.recipient;
   update avatar_private.trades set status='accepted' where id=trade.id;
   insert into avatar_private.activity(campaign_id,message) values(cid,coalesce(hero->>'name','Герой')||' → '||coalesce(target->>'name','Герой')||': '||trade.item_name||' ×'||trade.quantity);
  end if;
 else raise exception 'ACCESS_DENIED';
 end if;
 return '{}'::jsonb;
end $$;
