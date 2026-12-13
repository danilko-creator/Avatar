-- History integration, authorization and legacy timestamps. All changes rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('ffffffff-ffff-4fff-8fff-ffffffffff0'||n)::uuid,'authenticated','authenticated','avatar-battle-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,4) n;
insert into public.avatar_character_sheets(owner,characters) values
('ffffffff-ffff-4fff-8fff-ffffffffff01','[{"id":"enc","recordKind":"encounters","name":"Test battle","location":"Arena","participants":[{"id":"e","name":"SECRET_ENEMY","source":"SECRET_SOURCE","side":"enemy","maxHp":24,"ac":15,"initMod":2,"classId":"fire","level":5,"stats":{"str":14,"dex":14},"notes":"SECRET_NOTE","description":"SECRET_DESCRIPTION","actions":[{"id":"a","name":"SECRET_ABILITY","text":"SECRET_EFFECT","bonus":4,"dice":"2d6"}]},{"id":"old","name":"Old player copy","source":"Игрок · Маг воды · 3 ур.","maxHp":12}]},{"id":"loot","recordKind":"items","name":"Test reward","category":"Прочее","description":"Reward description","effect":"Reward effect"}]'),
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
 v:=public.avatar_campaign('map_fog_reset',jsonb_build_object('id',cid));
 v:=public.avatar_campaign('map_fog_patch',jsonb_build_object('id',cid,'l',0,'r',1,'t',0,'b',1,'reveal',true));
 v:=public.avatar_campaign('map_pin_save',jsonb_build_object('id',cid,'name','Hidden','description','Private','x',.5,'y',.5,'visible',false));
 v:=public.avatar_campaign('map_pin_save',jsonb_build_object('id',cid,'name','Visible','description','Public','x',.5,'y',.5,'visible',true));
 v:=public.avatar_campaign('map_draw',jsonb_build_object('id',cid,'kind','rect','points','[{"x":0,"y":0},{"x":1,"y":1}]'::jsonb,'color','#ff0000','layer','gm'));
 v:=public.avatar_campaign('map_scene_create',jsonb_build_object('id',cid,'name','Preparation'));bid:=(v->>'scene_id')::uuid;
 perform set_config('request.jwt.claim.sub',p::text,true);
 snapshot:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if jsonb_array_length(snapshot->'tokens')<>1 or jsonb_array_length(snapshot->'pins')<>1 or jsonb_array_length(snapshot->'drawings')<>0 then raise exception 'Player visibility fixture failed';end if;
 denied:=false;begin perform public.avatar_campaign('map_view',jsonb_build_object('id',cid,'preview_user',q::text));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Nonmaster impersonation allowed';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',bid,'preview_user',p::text));
 if v is distinct from snapshot then raise exception 'Player projection differs';end if;
 denied:=false;begin perform public.avatar_campaign('map_fog_reset',jsonb_build_object('id',cid,'preview_user',p::text));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Preview write accepted';end if;
 denied:=false;begin perform public.avatar_campaign('map_view',jsonb_build_object('id',cid,'preview_user',gm::text));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Master target accepted';end if;
 denied:=false;begin perform public.avatar_campaign('map_view',jsonb_build_object('id',cid,'preview_user','not-a-member'));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Invalid target accepted';end if;
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',bid));if v->>'scene_id'<>bid::text then raise exception 'GM scene restore failed';end if;
end $$;
rollback;
