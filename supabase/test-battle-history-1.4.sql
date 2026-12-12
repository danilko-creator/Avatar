-- History integration, authorization and legacy timestamps. All changes rolled back.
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


 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if not exists(select 1 from jsonb_array_elements(v->'history') j where j->>'battle_id'=bid::text and j->>'event'='created' and j->>'battle_status'='active') then raise exception 'Battle creation missing from GM history';end if;
 perform public.avatar_campaign('combat_roll',args||jsonb_build_object('unit_id',enemy,'request_id',gen_random_uuid(),'dice','1d20','label','SECRET_ROLL','hidden',true));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if not exists(select 1 from jsonb_array_elements(v->'history') j where j->>'battle_id'=bid::text and j->>'event'='created') or position('SECRET' in (v->'history')::text)>0 then raise exception 'Player history missing or leaked';end if;
 perform set_config('request.jwt.claim.sub',excluded::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if exists(select 1 from jsonb_array_elements(v->'history') j where j->>'kind'='battle') then raise exception 'Excluded player sees battle history';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 b:=public.avatar_campaign('view',jsonb_build_object('id',cid))->'battle';
 perform public.avatar_campaign('battle_finish',args||jsonb_build_object('revision',b->'revision'));
 perform public.avatar_campaign('combat_reward',jsonb_build_object('id',cid,'battle_id',bid,'request_id',gen_random_uuid(),'user_id',p,'xp',5,'gold',2));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if (select count(*) from jsonb_array_elements(v->'history') j where j->>'battle_id'=bid::text)<>2 then raise exception 'Expected creation and finish entries';end if;
 if not exists(select 1 from jsonb_array_elements(v->'history') j where j->>'event'='finished' and j->>'battle_id'=bid::text and j->>'created_at' is not null and j->>'round' is not null) then raise exception 'Finish timestamp missing';end if;
 if not exists(select 1 from jsonb_array_elements(v->'history') j where j->>'message' like '%+5 XP%') then raise exception 'Ordinary history was lost';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if (select count(*) from jsonb_array_elements(v->'history') j where j->>'battle_id'=bid::text)<>2 then raise exception 'Participant missing finished history';end if;
 archive:=public.avatar_campaign('combat_archive',jsonb_build_object('id',cid,'battle_id',bid));
 if archive->>'id'<>bid::text or position('SECRET' in archive::text)>0 then raise exception 'Archive leak';end if;
 perform set_config('request.jwt.claim.sub',excluded::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if exists(select 1 from jsonb_array_elements(v->'history') j where j->>'kind'='battle') then raise exception 'Excluded user sees completed fight';end if;
 perform set_config('test.history_campaign',cid::text,true);
 perform set_config('test.history_battle',bid::text,true);
end $$;
reset role;
-- Model a pre-migration battle with no recorded finish time; only the synthetic fixture is changed.
update avatar_private.battles set finished_at=null where id=current_setting('test.history_battle')::uuid;
set local role authenticated;
do $$
declare v jsonb;
begin
 perform set_config('request.jwt.claim.sub','ffffffff-ffff-4fff-8fff-ffffffffff02',true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',current_setting('test.history_campaign')));
 if (select count(*) from jsonb_array_elements(v->'history') j where j->>'kind'='battle')<>1 or not exists(select 1 from jsonb_array_elements(v->'history') j where j->>'event'='legacy_finished' and j->>'battle_status'='finished') then raise exception 'Legacy history must show one truthful entry';end if;
end $$;
rollback;
