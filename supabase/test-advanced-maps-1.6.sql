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
 if v->>'scene_id'<>cid::text then raise exception 'Legacy scene not migrated';end if;
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','player','subject',p::text,'x',.5,'y',.5));
 v:=public.avatar_campaign('map_scene_create',jsonb_build_object('id',cid,'name','Second scene'));bid:=(v->>'scene_id')::uuid;
 if bid=cid or jsonb_array_length(v->'tokens')<>0 or v->>'active_scene'<>cid::text then raise exception 'Scene isolation failed';end if;
 v:=public.avatar_campaign('map_image',jsonb_build_object('id',cid,'scene_id',bid,'revision',0,'image','data:image/png;base64,aGVsbG8=','x',-4,'y',-3,'w',12,'h',9));
 if v->>'image_version'<>(bid::text||':1') or (v->>'image_w')::numeric<>12 then raise exception 'Scene image scope failed';end if;
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',bid,'image_version',bid::text||':1'));
 if v?'image' then raise exception 'Scene image cache failed';end if;
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',cid,'image_version',bid::text||':1'));
 if not (v?'image') or v->>'image_version'<>'0' then raise exception 'Scene image invalidation failed';end if;

 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'scene_id',bid,'kind','player','subject',p::text,'x',.5,'y',.5));
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'scene_id',bid,'kind','player','subject',q::text,'x',3.5,'y',3.5));
 enemy:=(select j->>'id' from jsonb_array_elements(v->'tokens') j where j->>'subject'=q::text);
 v:=public.avatar_campaign('map_token_layer',jsonb_build_object('id',cid,'scene_id',bid,'token_id',enemy,'revision',0,'layer','gm','locked',true));
 v:=public.avatar_campaign('map_draw',jsonb_build_object('id',cid,'scene_id',bid,'kind','rect','points','[{"x":0,"y":0},{"x":1,"y":1}]'::jsonb,'color','#ff0000','layer','gm'));
 ability:=v#>>'{drawings,0,id}';
 v:=public.avatar_campaign('map_pin_save',jsonb_build_object('id',cid,'scene_id',bid,'name','Hidden note','description','SECRET','x',.5,'y',.5,'visible',false));
 v:=public.avatar_campaign('map_pin_save',jsonb_build_object('id',cid,'scene_id',bid,'name','Open note','description','Public','x',.5,'y',.5,'visible',true));
 v:=public.avatar_campaign('map_fog_reset',jsonb_build_object('id',cid,'scene_id',bid));
 v:=public.avatar_campaign('map_fog_patch',jsonb_build_object('id',cid,'scene_id',bid,'l',0,'r',1,'t',0,'b',1,'reveal',true));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',bid));
 if v->>'scene_id'<>cid::text or jsonb_array_length(v->'scenes')<>1 or jsonb_array_length(v->'tokens')<>1 then raise exception 'Preview leaked';end if;
 denied:=false;begin perform public.avatar_campaign('map_scene_activate',jsonb_build_object('id',cid,'scene_id',bid));exception when others then if sqlerrm in ('MAP_CONFLICT','ACCESS_DENIED') then denied:=true;else raise;end if;end;if not denied then raise exception 'Player switched scene';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_scene_activate',jsonb_build_object('id',cid,'scene_id',bid));
 if v->>'active_scene'<>bid::text then raise exception 'Activation failed';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if v->>'scene_id'<>bid::text or jsonb_array_length(v->'tokens')<>1 or jsonb_array_length(v->'drawings')<>0 or jsonb_array_length(v->'pins')<>1 or v#>>'{pins,0,name}'<>'Open note' then raise exception 'Visibility leaked';end if;
 denied:=false;begin perform public.avatar_campaign('map_draw',jsonb_build_object('id',cid,'scene_id',cid,'kind','rect','points','[{"x":0,"y":0},{"x":1,"y":1}]'::jsonb,'color','#ff0000'));exception when others then if sqlerrm='MAP_CONFLICT' then denied:=true;else raise;end if;end;if not denied then raise exception 'Stale scene accepted';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_background_lock',jsonb_build_object('id',cid,'scene_id',bid,'locked',true));
 denied:=false;begin perform public.avatar_campaign('map_image_transform',jsonb_build_object('id',cid,'scene_id',bid,'revision',v->'revision','x',0,'y',0,'w',20,'h',20));exception when others then if sqlerrm='MAP_LOCKED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Locked background changed';end if;
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'scene_id',cid));if jsonb_array_length(v->'tokens')<>1 or jsonb_array_length(v->'drawings')<>0 then raise exception 'Original scene corrupted';end if;
end $$;
rollback;
