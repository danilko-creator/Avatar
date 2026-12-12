-- Synthetic campaign battle; all changes are rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('ffffffff-ffff-4fff-8fff-ffffffffff0'||n)::uuid,'authenticated','authenticated','avatar-battle-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,4) n;
insert into public.avatar_character_sheets(owner,characters) values
('ffffffff-ffff-4fff-8fff-ffffffffff01','[{"id":"enc","recordKind":"encounters","name":"Test battle","location":"Arena","participants":[{"id":"e","name":"SECRET_ENEMY","source":"SECRET_SOURCE","side":"enemy","maxHp":24,"ac":15,"initMod":2,"classId":"fire","level":5,"stats":{"str":14,"dex":14},"notes":"SECRET_NOTE","description":"SECRET_DESCRIPTION","actions":[{"id":"a","name":"SECRET_ABILITY","text":"SECRET_EFFECT","bonus":4,"dice":"2d6"}]},{"id":"old","name":"Old player copy","source":"Игрок · Маг воды · 3 ур.","maxHp":12}]},{"id":"loot","recordKind":"items","name":"Test reward","category":"Прочее","description":"Reward description","effect":"Reward effect"}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff02','[{"id":"hero-a","recordKind":"player","name":"A","classId":"water","level":3,"hp":15,"resource":5,"stats":{"str":10,"dex":14},"skills":{},"inventory":[],"custom":[]}]'),
('ffffffff-ffff-4fff-8fff-ffffffffff03','[{"id":"hero-b","recordKind":"player","name":"B","classId":"earth","level":3,"hp":12,"resource":4,"stats":{"str":10,"dex":10},"skills":{},"inventory":[],"custom":[]}]'),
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
 bid:=(public.avatar_campaign('battle_start',jsonb_build_object('id',cid,'template_id','enc','scope','selected','players',jsonb_build_array(p,q)))->>'id')::uuid;
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 if jsonb_array_length(b->'units')<>3 then raise exception 'Wrong participants';end if;
 select j into u from jsonb_array_elements(b->'units') j where j->>'kind'='enemy';
 enemy:=u->>'id';ability:=u->'actions'->0->>'id';
 if u->>'name'<>'SECRET_ENEMY' or u->>'hp'<>'24' then raise exception 'Master missing stats';end if;
 args:=jsonb_build_object('id',cid,'battle_id',bid,'revision',0);

 -- Confirm a deterministic initiative order and begin the first player turn.
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('unit_id','p:'||p,'value',20));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('revision',b->'revision','unit_id','p:'||q,'value',10));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_initiative',args||jsonb_build_object('revision',b->'revision','unit_id',enemy,'value',5));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_begin',args||jsonb_build_object('revision',b->'revision'));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 rev:=(b->>'revision')::bigint;
 perform public.avatar_campaign('combat_roll',args||jsonb_build_object('unit_id',enemy,'request_id',gen_random_uuid(),'dice','1d20+2','hidden',true));
 perform set_config('request.jwt.claim.sub',p::text,true);
 request:=gen_random_uuid();
 roll:=public.avatar_campaign('combat_roll',args||jsonb_build_object('unit_id',enemy,'request_id',request,'dice','2d6+3'));
 if public.avatar_campaign('combat_roll',args||jsonb_build_object('request_id',request,'dice','2d6+3'))<>roll then raise exception 'Roll replay duplicated';end if;
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'combat'->'events')<>1 or v#>>'{combat,events,0,unit_id}'<>'p:'||p then raise exception 'Hidden roll or actor spoofed';end if;
 ev:=v#>'{combat,events,0,payload}';if (ev->>'total')::integer not between 5 and 15 then raise exception 'Invalid roll total';end if;
 event:=(public.avatar_campaign('combat_propose',args||jsonb_build_object('request_id',gen_random_uuid(),'target_id',enemy,'name','Attack','slot','action','effect','damage','cost',2,'amount',7))->>'id')::uuid;
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));if h->>'resource'<>'5' then raise exception 'Resource spent before approval';end if;
 denied:=false;begin perform public.avatar_campaign('combat_approve',args||jsonb_build_object('revision',rev,'event_id',event,'outcome','hit'));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Player approved own action';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('combat_approve',args||jsonb_build_object('revision',rev,'event_id',event,'outcome','hit'));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));b:=v->'battle';
 select j into u from jsonb_array_elements(b->'units') j where j->>'id'=enemy;
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 if u->>'hp'<>'17' or h->>'resource'<>'3' or v->'combat'->'economy'->('p:'||p)->>'action'<>'1' then raise exception 'Approval did not spend resource, action and HP';end if;
 perform set_config('request.jwt.claim.sub',q::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if position('private_result' in (v->'combat')::text)>0 or position('Attack' in (v->'combat')::text)>0 or v->'combat'->'economy'?('p:'||p) then raise exception 'Peer combat data leak';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('combat_undo',args||jsonb_build_object('revision',b->'revision','event_id',event));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));b:=v->'battle';select j into u from jsonb_array_elements(b->'units') j where j->>'id'=enemy;
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));if u->>'hp'<>'24' or h->>'resource'<>'5' then raise exception 'Undo failed';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 -- Calculator state is only committed when the GM approves; mixed dice are resolved by the server.
 event:=(public.avatar_campaign('combat_propose',args||jsonb_build_object('request_id',gen_random_uuid(),'target_id',enemy,'name','Calculator attack','slot','bonus','effect','damage','cost',1,'effect_dice','1d4+1d6+2','calc',jsonb_build_object('expected_resource',5,'expected_state',null,'state',jsonb_build_object('classId','water','used',2,'moonSpent',0),'recovery',0)))->>'id')::uuid;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('combat_approve',args||jsonb_build_object('revision',b->'revision','event_id',event,'outcome','hit','amount',4));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));b:=v->'battle';
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));if h->>'resource'<>'4' or h#>>'{calcState,used}'<>'2' then raise exception 'Calculator state not committed';end if;
 perform public.avatar_campaign('combat_undo',args||jsonb_build_object('revision',b->'revision','event_id',event));
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform set_config('request.jwt.claim.sub',p::text,true);
 event:=(public.avatar_campaign('combat_propose',args||jsonb_build_object('request_id',gen_random_uuid(),'target_id',enemy,'name','Effect','slot','action','effect','effect','condition','Slowed','duration',1,'cost',1))->>'id')::uuid;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('combat_approve',args||jsonb_build_object('revision',b->'revision','event_id',event,'outcome','hit'));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));b:=v->'battle';
 if jsonb_array_length(v->'combat'->'effects')<>1 then raise exception 'Effect missing';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));if jsonb_array_length(v->'combat'->'effects')<>0 then raise exception 'Hidden effect leaked';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 for rev in 1..3 loop
  perform public.avatar_campaign('battle_next',args||jsonb_build_object('revision',b->'revision'));
  b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 end loop;
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'combat'->'effects')<>0 or v->'combat'->'economy'->('p:'||p)->>'action'<>'0' then raise exception 'Round effect or economy reset failed';end if;
 perform public.avatar_campaign('battle_finish',args||jsonb_build_object('revision',b->'revision'));
 archive:=public.avatar_campaign('combat_archive',jsonb_build_object('id',cid,'battle_id',bid));
 if archive->>'id'<>bid::text or jsonb_array_length(archive->'participants')<>2 then raise exception 'Archive missing';end if;
 request:=gen_random_uuid();
 perform public.avatar_campaign('combat_reward',jsonb_build_object('id',cid,'battle_id',bid,'request_id',request,'user_id',p,'xp',20,'gold',3,'item_id','loot','quantity',2));
 perform public.avatar_campaign('combat_reward',jsonb_build_object('id',cid,'battle_id',bid,'request_id',request,'user_id',p,'xp',20,'gold',3,'item_id','loot','quantity',2));
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));if h->>'xp'<>'20' or h->>'gold'<>'3' or jsonb_array_length(h->'inventory')<>1 or h#>>'{inventory,0,qty}'<>'2' or h#>>'{inventory,0,customDefinition,effect}'<>'Reward effect' then raise exception 'Reward missing or duplicated';end if;
 perform set_config('request.jwt.claim.sub',excluded::text,true);
 denied:=false;begin perform public.avatar_campaign('combat_archive',jsonb_build_object('id',cid,'battle_id',bid));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Excluded player read archive';end if;
 if (select count(*) from public.avatar_campaign_signals where owner<>excluded)>0 then raise exception 'Realtime RLS leak';end if;
end $$;
rollback;
