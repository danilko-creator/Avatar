-- History integration, authorization and legacy timestamps. All changes rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('ffffffff-ffff-4fff-8fff-ffffffffff0'||n)::uuid,'authenticated','authenticated','avatar-battle-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,4) n;
insert into public.avatar_character_sheets(owner,characters) values
('ffffffff-ffff-4fff-8fff-ffffffffff01','[{"id":"npc171","name":"Guardian","classId":"earth","recordKind":"detailed","level":5,"resource":8,"stats":{"con":16}},{"id":"simple171","name":"Guard","recordKind":"simple","hp":8},{"id":"enc","recordKind":"encounters","name":"Test battle","location":"Arena","participants":[{"id":"e","name":"SECRET_ENEMY","source":"SECRET_SOURCE","side":"enemy","maxHp":24,"ac":15,"initMod":2,"classId":"fire","level":5,"stats":{"str":14,"dex":14},"notes":"SECRET_NOTE","description":"SECRET_DESCRIPTION","actions":[{"id":"a","name":"SECRET_ABILITY","text":"SECRET_EFFECT","bonus":4,"dice":"2d6"}]},{"id":"old","name":"Old player copy","source":"Игрок · Маг воды · 3 ур.","maxHp":12}]},{"id":"loot","recordKind":"items","name":"Test reward","category":"Прочее","description":"Reward description","effect":"Reward effect"}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff02','[{"id":"hero-a","recordKind":"player","name":"A","companions":[{"id":"pet-a","name":"Питомец","level":3,"hp":12}],"classId":"water","level":3,"hp":15,"resource":5,"stats":{"str":10,"dex":14},"skills":{},"inventory":[],"custom":[]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff03','[{"id":"hero-b","recordKind":"player","name":"B","companions":[{"id":"pet-b","name":"Другой питомец","level":2,"hp":8}],"classId":"earth","level":3,"hp":12,"resource":4,"stats":{"str":10,"dex":10},"skills":{},"inventory":[],"custom":[]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff04','[{"id":"hero-c","recordKind":"player","name":"C","classId":"fire","level":3,"hp":10,"resource":3,"stats":{"str":10,"dex":10},"skills":{},"inventory":[],"custom":[]}]');
set local role authenticated;
do $$
declare gm uuid:='ffffffff-ffff-4fff-8fff-ffffffffff01'; p uuid:='ffffffff-ffff-4fff-8fff-ffffffffff02'; q uuid:='ffffffff-ffff-4fff-8fff-ffffffffff03'; excluded uuid:='ffffffff-ffff-4fff-8fff-ffffffffff04'; cid uuid; code text; member uuid; bid uuid; b jsonb; v jsonb; u jsonb; enemy text; ability text; h jsonb; args jsonb; denied boolean; event uuid; ev jsonb; rev bigint; request uuid; before_hp integer; snapshot jsonb; roll jsonb; archive jsonb;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"Battle test"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 foreach member in array array[p,q,excluded] loop
  perform set_config('request.jwt.claim.sub',member::text,true);
  perform public.avatar_campaign('join',jsonb_build_object('code',code));
  perform set_config('request.jwt.claim.sub',gm::text,true);
  perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',member));
  perform set_config('request.jwt.claim.sub',member::text,true);
  perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id',case when member=p then 'hero-a' when member=q then 'hero-b' else 'hero-c' end));
 end loop;
 perform set_config('request.jwt.claim.sub',gm::text,true);





 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','player','subject',p::text,'x',.5,'y',.5));
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','player','subject',q::text,'x',2.5,'y',2.5));

 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','npc','subject','npc171','x',1.5,'y',.5));
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','npc','subject','simple171','x',4.5,'y',.5));
 if (select count(*) from jsonb_array_elements(v->'tokens') j where j?'reserve')<>1 then raise exception 'GM reserve scope';end if;
 select j into strict h from jsonb_array_elements(v->'tokens') j where j->>'subject'='npc171';
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if (select count(*) from jsonb_array_elements(v->'tokens') j where j?'reserve')<>1 then raise exception 'Player reserve scope';end if;
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 select j into strict b from jsonb_array_elements(v->'tokens') j where j->>'subject'=q::text;
 args:=jsonb_build_object('id',cid,'token_id',u->'id','revision',u->'revision','expected',u->'reserve','operation','apply','load',2,'cost',2,'state','{}'::jsonb,'tech','area','params','{"v":1,"p":1}'::jsonb,'report','{"title":"Test","ds":[{"count":3,"die":6}]}'::jsonb,'targets',jsonb_build_array(jsonb_build_object('id',b->'id','revision',b->'revision')),'skipped','[]'::jsonb);
 begin perform public.avatar_campaign('map_reserve',args||jsonb_build_object('token_id',h->'id'));raise exception 'BYPASS';exception when others then if sqlerrm<>'ACCESS_DENIED' then raise;end if;end;
 begin perform public.avatar_campaign('map_reserve_log',jsonb_build_object('id',cid));raise exception 'READ';exception when others then if sqlerrm<>'ACCESS_DENIED' then raise;end if;end;
 begin perform public.avatar_campaign('map_reserve',args||'{"params":{"v":7}}'::jsonb);raise exception 'LIMIT';exception when others then if sqlerrm<>'RESERVE_LIMIT' then raise;end if;end;
 v:=public.avatar_campaign('map_reserve',args);
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 if u#>>'{reserve,resource}' is distinct from '3' or u#>>'{reserve,calcState,used}' is distinct from '2' then raise exception 'DEBIT';end if;
 begin perform public.avatar_campaign('map_reserve',args);raise exception 'REPLAY';exception when others then if sqlerrm<>'RESERVE_CONFLICT' then raise;end if;end;
 v:=public.avatar_campaign('map_reserve',args||jsonb_build_object('expected',u->'reserve','operation','resetRound'));
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 if u#>>'{reserve,resource}' is distinct from '3' or u#>>'{reserve,calcState,used}' is distinct from '0' then raise exception 'RESET';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_reserve',args||jsonb_build_object('expected',h->'reserve','token_id',h->'id','revision',h->'revision'));
 select j into strict h from jsonb_array_elements(v->'tokens') j where j->>'subject'='npc171';
 if h#>>'{reserve,resource}' is distinct from '6' then raise exception 'NPC';end if;
 v:=public.avatar_campaign('map_reserve_log',jsonb_build_object('id',cid));
 if jsonb_array_length(v)<>2 or v#>>'{0,actor}' is distinct from 'Guardian' then raise exception 'LOG';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 args:=jsonb_build_object('id',cid,'token_id',u->'id','revision',u->'revision','expected',u->'reserve','operation','apply','tech','hold','element','water','cost',1,'load',1,'state','{}'::jsonb,'report','{"ds":[],"title":"Wall"}'::jsonb,'params','{"v":1,"stable":false}'::jsonb,'cells','[{"x":0.5,"y":1.5}]'::jsonb);
 v:=public.avatar_campaign('map_reserve',args);
 if v#>>'{structures,0,keep}' is distinct from '1' then raise exception 'CREATE %',v->'structures';end if;
 event:=(v#>>'{structures,0,id}')::uuid;
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 if u#>>'{reserve,resource}' is distinct from '2' then raise exception 'BILL';end if;
 perform set_config('request.jwt.claim.sub',q::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if v#>>'{structures,0,id}' is distinct from event::text or v#>'{structures,0}'?'hero' then raise exception 'VISIBILITY';end if;
 begin perform public.avatar_campaign('map_structure_remove',jsonb_build_object('id',cid,'structure_id',event));raise exception 'DELETE';exception when others then if sqlerrm<>'ACCESS_DENIED' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',p::text,true);
 args:=args||jsonb_build_object('structure_id',event,'expected',u->'reserve','operation','maintain');
 begin perform public.avatar_campaign('map_reserve',args);raise exception 'DOUBLE';exception when others then if sqlerrm<>'RESERVE_CONFLICT' then raise;end if;end;
 v:=public.avatar_campaign('map_reserve',args||'{"operation":"resetRound"}'::jsonb);
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 v:=public.avatar_campaign('map_reserve',args||jsonb_build_object('expected',u->'reserve'));
 select j into strict u from jsonb_array_elements(v->'tokens') j where j->>'subject'=p::text;
 if u#>>'{reserve,resource}' is distinct from '1' or v#>>'{structures,0,paid}' is distinct from 'true' then raise exception 'KEEP';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_structure_remove',jsonb_build_object('id',cid,'structure_id',event));
 if v->'structures'<>'[]'::jsonb then raise exception 'REMOVE';end if;
end $$;
rollback;