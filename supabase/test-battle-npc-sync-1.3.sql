-- Synthetic NPC combat sync test. All changes rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('dddddddd-dddd-4ddd-8ddd-ddddddddddd'||n)::uuid,'authenticated','authenticated','npc-combat-sync-'||n||'@example.invalid','{}'::jsonb from generate_series(1,3)n;
insert into public.avatar_character_sheets(owner,characters) values
('dddddddd-dddd-4ddd-8ddd-ddddddddddd1','[{"id":"npc-a","recordKind":"detailed","name":"Known NPC","classId":"earth","level":5,"hp":19,"resource":5,"stats":{"con":14,"str":16,"dex":12},"hpBonus":0,"resBonus":0,"acOverride":"","appearance":"Blue robe","notes":"SECRET_NOTES","bio":"SECRET_BIO"},{"id":"npc-b","recordKind":"simple","name":"Secret guard","maxHp":11,"hp":6,"ac":12,"stats":{"dex":12},"description":"Guard"},{"id":"enc","recordKind":"encounters","name":"NPC fight","participants":[{"id":"a","npcId":"npc-a","name":"OLD_COPY","maxHp":10,"hp":10,"actions":[{"id":"attack","name":"SECRET_ATTACK","text":"Attack"}]}]}]'),
('dddddddd-dddd-4ddd-8ddd-ddddddddddd2','[{"id":"hero","recordKind":"player","name":"Hero","classId":"water","level":3,"hp":15,"resource":5,"stats":{"dex":10},"skills":{},"inventory":[],"custom":[]}]');
set local role authenticated;
do $$
declare gm uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd1'; p uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd2'; cid uuid; code text; bid uuid; v jsonb; b jsonb; u jsonb; npc jsonb; enemy text; guard text; ability text; args jsonb; cfg jsonb; sheets jsonb; rejected boolean;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"NPC sync test"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p));
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','hero'));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cfg:=jsonb_build_object('id',cid,'npc_id','npc-a','visible',true,'fields',jsonb_build_array('name','health','appearance'),'facts',jsonb_build_array(jsonb_build_object('title','Known fact','text','Known text','visible',true),jsonb_build_object('title','Secret','text','SECRET_FACT','visible',false)));
 perform public.avatar_campaign('npc_config',cfg);
 bid:=(public.avatar_campaign('battle_start',jsonb_build_object('id',cid,'template_id','enc','scope','all'))->>'id')::uuid;
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 select j into u from jsonb_array_elements(b->'units')j where j->>'npc_id'='npc-a';
 enemy:=u->>'id';ability:=u->'actions'->0->>'id';
 if enemy is null or u->>'name'<>'Known NPC' or u->>'hp'<>'19' or u->>'maxHp'<>'44' or u->>'resource'<>'5' then raise exception 'Link did not use canonical sheet: %',u;end if;
 args:=jsonb_build_object('id',cid,'battle_id',bid,'unit_id',enemy,'revision',b->'revision','npc_version',u->>'npc_version');
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 select j into u from jsonb_array_elements(v->'battle'->'units')j where j->>'id'=enemy;
 if u->>'name'<>'Known NPC' or u->>'hp'<>'19' or u->>'description'<>'Blue robe' or u->'facts'->0->>'text'<>'Known text' or u?|array['npc_id','npc_version','resource','ac','stats','actions','classId','notes'] or position('SECRET' in u::text)>0 then raise exception 'Battle disclosure leak or inheritance missing: %',u;end if;
 rejected:=false;
 begin perform public.avatar_campaign('battle_update',args||jsonb_build_object('patch','{"hp":1}'::jsonb));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Player modified linked NPC';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('battle_damage',args||'{"mode":"damage","amount":5}');
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 select j into u from jsonb_array_elements(b->'units')j where j->>'id'=enemy;
 if u->>'hp'<>'14' then raise exception 'Battle damage not persisted: %',u;end if;
 args:=args||jsonb_build_object('revision',b->'revision','npc_version',u->>'npc_version');
 perform public.avatar_campaign('battle_update',args||jsonb_build_object('patch',jsonb_build_object('hp',12,'resource',3,'maxHp',50,'maxResource',12,'ac',17,'stats',jsonb_build_object('str',18,'con',14,'dex',12),'conditions','Stunned','revealed',jsonb_build_array('name','health','resource','ac','stat:str','conditions','action:'||ability))));
 select characters into sheets from public.avatar_character_sheets where owner=gm;
 if sheets#>>'{0,hp}'<>'12' or sheets#>>'{0,resource}'<>'3' or sheets#>>'{0,acOverride}'<>'17' or sheets#>>'{0,stats,str}'<>'18' or sheets#>>'{0,bio}'<>'SECRET_BIO' then raise exception 'Canonical NPC edits not saved: %',sheets->0;end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));select j into u from jsonb_array_elements(v->'battle'->'units')j where j->>'id'=enemy;
 npc:=v->'npcs'->0;
 if u->>'hp'<>'12' or u->>'maxHp'<>'50' or u->>'maxResource'<>'12' or u->>'ac'<>'17' or u#>>'{stats,str}'<>'18' or u->'actions'->0->>'name'<>'SECRET_ATTACK' or u?'description' or u->'stats'?'dex' then raise exception 'Combat disclosure mismatch: %',u;end if;
 if npc#>>'{health,hp}'<>'12' or npc#>>'{health,max}'<>'50' or npc#>>'{resource,current}'<>'3' or npc#>>'{stats,str}'<>'18' or npc->'actions'->0->>'name'<>'SECRET_ATTACK' or npc?'appearance' or npc->'stats'?'dex' or position('SECRET_FACT' in npc::text)>0 then raise exception 'NPC tab out of sync: %',npc;end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 -- Direct sheet edit propagates back to the active battle.
 select characters into sheets from public.avatar_character_sheets where owner=gm;
 perform public.avatar_save_sheets(sheets,jsonb_set(sheets,'{0,hp}','9'::jsonb));
 perform public.avatar_campaign('npc_config',cfg||'{"fields":["name","health"]}');
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));select j into u from jsonb_array_elements(v->'battle'->'units')j where j->>'id'=enemy;
 if u->>'hp'<>'9' or u?|array['resource','ac','actions','stats'] then raise exception 'Reverse sync failed: %',u;end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_add',jsonb_build_object('id',cid,'battle_id',bid,'revision',b->'revision','unit',jsonb_build_object('npcId','npc-b','name','Outdated guard','maxHp',30)));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 select j into u from jsonb_array_elements(b->'units')j where j->>'npc_id'='npc-b';guard:=u->>'id';
 if u->>'hp'<>'6' then raise exception 'Simple NPC link failed';end if;
 perform public.avatar_campaign('battle_update',jsonb_build_object('id',cid,'battle_id',bid,'revision',b->'revision','unit_id',guard,'npc_version',u->>'npc_version','patch','{"hp":3,"revealed":["health"]}'::jsonb));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));select j into u from jsonb_array_elements(v->'battle'->'units')j where j->>'id'=guard;
 if u->>'hp'<>'3' or u?'name' or not exists(select 1 from jsonb_array_elements(v->'npcs')j where j#>>'{health,hp}'='3' and not(j?'name')) then raise exception 'Simple NPC disclosure sync failed';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_finish',jsonb_build_object('id',cid,'battle_id',bid,'revision',b->'revision'));
 select characters into sheets from public.avatar_character_sheets where owner=gm;
 if sheets#>>'{0,hp}'<>'9' or sheets#>>'{1,hp}'<>'3' then raise exception 'Final NPC stats lost';end if;
end $$;
rollback;
