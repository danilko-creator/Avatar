-- Synthetic campaign and NPC records only; all changes roll back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee'||n)::uuid,'authenticated','authenticated','avatar-npc-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,3) n;
insert into public.avatar_character_sheets(owner,characters) values('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1','[{"id":"npc-a","recordKind":"detailed","name":"SECRET_NAME","classId":"earth","level":5,"hp":19,"stats":{"con":14},"hpBonus":0,"portrait":"SECRET_PORTRAIT","appearance":"Blue robe","notes":"SECRET_NOTES","bio":"SECRET_BIO","inventory":[{"name":"SECRET_ITEM"}]},{"id":"npc-b","recordKind":"simple","name":"Guard","hp":6,"maxHp":11,"description":"Armored","occupation":"Guard","notes":"SECRET_GUARD"},{"id":"hero","recordKind":"player","name":"Not NPC"}]');
set local role authenticated;
do $$
declare gm uuid:='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1'; p uuid:='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2'; outsider uuid:='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee3'; cid uuid; cid2 uuid; code text; v jsonb; a jsonb; args jsonb; denied boolean;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"NPC test"}')->>'id')::uuid;
 cid2:=(public.avatar_campaign('create','{"name":"Other campaign"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p));
 args:=jsonb_build_object('id',cid,'npc_id','npc-a','visible',true,'fields',jsonb_build_array('appearance'),'facts',jsonb_build_array(jsonb_build_object('title','Known','text','Public fact','visible',true),jsonb_build_object('title','Secret','text','SECRET_FACT','visible',false)));
 perform public.avatar_campaign('npc_config',args);
 perform public.avatar_campaign('npc_config',jsonb_build_object('id',cid,'npc_id','npc-b','visible',false,'fields',jsonb_build_array('name'),'facts','[]'::jsonb));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'npcs')<>2 or position('SECRET_FACT' in (v->'npcs')::text)=0 then raise exception 'GM missing configuration';end if;
 if public.avatar_campaign('view',jsonb_build_object('id',cid2))->'npcs'<>'[]'::jsonb then raise exception 'NPC visibility leaked to another campaign';end if;
 denied:=false;
 begin perform public.avatar_campaign('npc_config',args||'{"npc_id":"hero"}');exception when others then if sqlerrm='INVALID_NPC' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Non-NPC sheet accepted';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'npcs')<>1 then raise exception 'Hidden NPC visible';end if;
 a:=v->'npcs'->0;
 if a->>'appearance' is distinct from 'Blue robe' or a->'facts'->0->>'text' is distinct from 'Public fact' or jsonb_array_length(a->'facts')<>1 or position('SECRET' in a::text)>0 or a?|array['name','class','level','health','portrait','npc_id','fields','notes','inventory'] then raise exception 'Private NPC info leaked';end if;
 denied:=false;
 begin perform public.avatar_campaign('npc_config',args);exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Player changed NPC disclosure';end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 denied:=false;
 begin perform public.avatar_campaign('view',jsonb_build_object('id',cid));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Outsider viewed NPC';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('npc_config',args||'{"fields":["name","health","class","level"],"facts":[]}');
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));a:=v->'npcs'->0;
 if a->>'name' is distinct from 'SECRET_NAME' or a->>'class' is distinct from 'earth' or a->>'level' is distinct from '5' or (a#>>'{health,hp}')::numeric<>19 or (a#>>'{health,max}')::numeric<>44 or a?'appearance' then raise exception 'Revealed fields incorrect';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('npc_config',args||'{"visible":false}');
 perform set_config('request.jwt.claim.sub',p::text,true);
 if public.avatar_campaign('view',jsonb_build_object('id',cid))->'npcs'<>'[]'::jsonb then raise exception 'NPC hide failed';end if;
end $$;
rollback;
