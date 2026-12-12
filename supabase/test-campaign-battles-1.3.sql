-- Synthetic campaign battle; all changes are rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('ffffffff-ffff-4fff-8fff-ffffffffff0'||n)::uuid,'authenticated','authenticated','avatar-battle-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,4) n;
insert into public.avatar_character_sheets(owner,characters) values
('ffffffff-ffff-4fff-8fff-ffffffffff01','[{"id":"enc","recordKind":"encounters","name":"Test battle","location":"Arena","participants":[{"id":"e","name":"SECRET_ENEMY","source":"SECRET_SOURCE","side":"enemy","maxHp":24,"ac":15,"initMod":2,"classId":"fire","level":5,"stats":{"str":14,"dex":14},"notes":"SECRET_NOTE","description":"SECRET_DESCRIPTION","actions":[{"id":"a","name":"SECRET_ABILITY","text":"SECRET_EFFECT","bonus":4,"dice":"2d6"}]},{"id":"old","name":"Old player copy","source":"Игрок · Маг воды · 3 ур.","maxHp":12}]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff02','[{"id":"hero-a","recordKind":"player","name":"A","classId":"water","level":3,"hp":15,"resource":5,"stats":{"str":10,"dex":14},"skills":{},"inventory":[],"custom":[]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff03','[{"id":"hero-b","recordKind":"player","name":"B","classId":"earth","level":3,"hp":12,"resource":4,"stats":{"str":10,"dex":10},"skills":{},"inventory":[],"custom":[]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff04','[{"id":"hero-c","recordKind":"player","name":"C","classId":"fire","level":3,"hp":10,"resource":3,"stats":{"str":10,"dex":10},"skills":{},"inventory":[],"custom":[]}]');
set local role authenticated;
do $$
declare gm uuid:='ffffffff-ffff-4fff-8fff-ffffffffff01'; p uuid:='ffffffff-ffff-4fff-8fff-ffffffffff02'; q uuid:='ffffffff-ffff-4fff-8fff-ffffffffff03'; excluded uuid:='ffffffff-ffff-4fff-8fff-ffffffffff04'; cid uuid; code text; member uuid; bid uuid; b jsonb; v jsonb; u jsonb; enemy text; ability text; h jsonb; args jsonb; denied boolean;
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
 bid:=(public.avatar_campaign('battle_start',jsonb_build_object('id',cid,'template_id','enc','scope','selected','players',jsonb_build_array(p,q)))->>'id')::uuid;
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if jsonb_array_length(b->'units')<>3 then raise exception 'Wrong participants';end if;
 select j into u from jsonb_array_elements(b->'units') j where j->>'kind'='enemy';
 enemy:=u->>'id';ability:=u->'actions'->0->>'id';
 if u->>'name'<>'SECRET_ENEMY' or u->>'hp'<>'24' then raise exception 'Master missing stats';end if;
 args:=jsonb_build_object('id',cid,'battle_id',bid,'revision',0);
 perform set_config('request.jwt.claim.sub',excluded::text,true);
 if public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle' is distinct from 'null'::jsonb then raise exception 'Excluded player sees battle';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 select j into u from jsonb_array_elements(b->'units') j where j->>'id'=enemy;
 if u?|array['name','hp','maxHp','ac','classId','stats','source','notes','actions','description','initiative','revealed'] or position('SECRET' in b::text)>0 then raise exception 'Enemy data leak';end if;
 denied:=false;
 begin perform public.avatar_campaign('battle_update',args||jsonb_build_object('unit_id',enemy,'patch','{"hp":1}'::jsonb));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Player edited enemy';end if;
 denied:=false;
 begin perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('unit_id','p:'||q,'value',20));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Player edited peer initiative';end if;
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',h,'replacement',h||'{"hp":11,"resource":2}'::jsonb));
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('unit_id','p:'||p,'value',20));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 args:=args||jsonb_build_object('revision',b->'revision');
 perform public.avatar_campaign('battle_update',args||jsonb_build_object('unit_id',enemy,'patch',jsonb_build_object('revealed',jsonb_build_array('health','stat:str','action:'||ability))));
 denied:=false;
 begin perform public.avatar_campaign('battle_damage',args||jsonb_build_object('unit_id',enemy,'mode','damage','amount',4));exception when others then if sqlerrm='BATTLE_CONFLICT' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Stale battle edit accepted';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 select j into u from jsonb_array_elements(b->'units') j where j->>'id'=enemy;
 if u->>'hp'<>'24' or u#>>'{stats,str}'<>'14' or u->'actions'->0->>'name'<>'SECRET_ABILITY' or u?|array['name','classId','ac','description','notes','source'] or u->'stats'?'dex' then raise exception 'Selective disclosure incorrect';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 args:=args||jsonb_build_object('revision',b->'revision');
 perform public.avatar_campaign('battle_damage',args||jsonb_build_object('unit_id',enemy,'mode','damage','amount',4));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('revision',b->'revision','unit_id','p:'||q,'value',10));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('revision',b->'revision','unit_id',enemy,'value',15));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_begin',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if b->>'turn_id'<>'p:'||p then raise exception 'Initiative order incorrect';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('battle_end_turn',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if b->>'turn_id'<>enemy then raise exception 'Turn advance incorrect';end if;
 select j into u from jsonb_array_elements(b->'units') j where j->>'id'=enemy;
 if u->>'hp'<>'20' then raise exception 'Damage sync incorrect';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('battle_next',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_next',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if b->>'round'<>'2' or b->>'turn_id'<>'p:'||p then raise exception 'Round advancement incorrect';end if;
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 if h->>'hp'<>'11' or h->>'resource'<>'2' then raise exception 'Canonical hero sheet not saved';end if;
 perform public.avatar_campaign('battle_finish',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if b->>'status'<>'finished' then raise exception 'Finish failed';end if;
 perform public.avatar_campaign('battle_start',jsonb_build_object('id',cid,'template_id','enc','scope','all'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if jsonb_array_length(b->'units')<>4 then raise exception 'All participants failed';end if;
end $$;
rollback;
