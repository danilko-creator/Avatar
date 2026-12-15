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

 v:=public.avatar_campaign('map_barrier_save',jsonb_build_object('id',cid,'kind','door','ax',1.5,'ay',-1,'bx',1.5,'by',4));
 enemy:=v->'barriers'->0->>'id';
 v:=public.avatar_campaign('map_lighting_settings',jsonb_build_object('id',cid,'enabled',true,'ambient','day','revision',0));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'tokens')<>1 or jsonb_array_length(v->'visible_cells')=0 or jsonb_array_length(v->'barriers')<>1 then raise exception 'Closed door visibility fixture failed: % % %',jsonb_array_length(v->'tokens'),jsonb_array_length(v->'visible_cells'),jsonb_array_length(v->'barriers');end if;
 u:=v->'tokens'->0; snapshot:=v;
 denied:=false;begin perform public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',u->>'id','revision',u->'revision','x',2.5,'y',.5));exception when others then if sqlerrm='MAP_BLOCKED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Closed door allowed move';end if;
 denied:=false;begin perform public.avatar_campaign('map_lighting_settings',jsonb_build_object('id',cid,'enabled',false,'ambient','day','revision',1));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Player changed light settings';end if;
 v:=public.avatar_campaign('map_door_toggle',jsonb_build_object('id',cid,'barrier_id',enemy,'revision',0));
 if jsonb_array_length(v->'tokens')<>2 then raise exception 'Open door still blocked visibility';end if;
 v:=public.avatar_campaign('map_portable_light',jsonb_build_object('id',cid,'token_id',u->>'id','revision',u->'revision','enabled',true,'radius_feet',10));
 if not exists(select 1 from jsonb_array_elements(v->'tokens') j where j->>'id'=u->>'id' and (j->>'portable_feet')::numeric=10 and j->'portable_on'='true') then raise exception 'Portable light not saved';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_lighting_settings',jsonb_build_object('id',cid,'enabled',true,'ambient','night','revision',1));
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'preview_user',p));
 if jsonb_array_length(v->'tokens')<>1 or jsonb_array_length(v->'visible_cells')=0 then raise exception 'Night light radius not enforced';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 snapshot:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if v is distinct from snapshot then raise exception 'GM preview differs';end if;
 v:=public.avatar_campaign('map_portable_light',jsonb_build_object('id',cid,'token_id',u->>'id','revision',1,'enabled',false,'radius_feet',10));
 if jsonb_array_length(v->'visible_cells')<>0 or jsonb_array_length(v->'explored_cells')=0 then raise exception 'Exploration memory lost or dark map revealed';end if;

 -- Player cannot move/remove/re-place to bypass collision, edit another light, or open a locked door.
 denied:=false;begin perform public.avatar_campaign('map_remove',jsonb_build_object('id',cid,'token_id',u->>'id','revision',2));exception when others then if sqlerrm='MAP_GM_PLACE' then denied:=true;else raise;end if;end;if not denied then raise exception 'Placement bypass';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_lighting_settings',jsonb_build_object('id',cid,'enabled',true,'ambient','day','revision',2));
 v:=public.avatar_campaign('map_barrier_save',jsonb_build_object('id',cid,'barrier_id',enemy,'revision',1,'kind','window','ax',1.5,'ay',-1,'bx',1.5,'by',4));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'tokens')<>2 then raise exception 'Window blocks vision';end if;
 denied:=false;begin perform public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',u->>'id','revision',2,'x',2.5,'y',.5));exception when others then if sqlerrm='MAP_BLOCKED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Window allowed movement';end if;
 h:=(select j from jsonb_array_elements(v->'tokens') j where j->>'subject'=q::text);
 denied:=false;begin perform public.avatar_campaign('map_portable_light',jsonb_build_object('id',cid,'token_id',h->>'id','revision',h->'revision','enabled',true,'radius_feet',150));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Edited another source';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_barrier_save',jsonb_build_object('id',cid,'barrier_id',enemy,'revision',2,'kind','door','ax',1.5,'ay',-1,'bx',1.5,'by',4,'locked',true));
 perform set_config('request.jwt.claim.sub',p::text,true);
 denied:=false;begin perform public.avatar_campaign('map_door_toggle',jsonb_build_object('id',cid,'barrier_id',enemy,'revision',3));exception when others then if sqlerrm='DOOR_LOCKED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Locked door opened';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_fog_reset',jsonb_build_object('id',cid));
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid,'preview_user',p));
 if jsonb_array_length(v->'visible_cells')<>0 then raise exception 'Manual fog overridden';end if;
 v:=public.avatar_campaign('map_scene_create',jsonb_build_object('id',cid,'name','Separate scene'));
 if v->'dynamic_vision'='true' or jsonb_array_length(v->'barriers')<>0 or jsonb_array_length(v->'lights')<>0 then raise exception 'Lighting leaked between scenes';end if;
 v:=public.avatar_campaign('map_barrier_save',jsonb_build_object('id',cid,'scene_id',v->>'scene_id','kind','wall','ax',0,'ay',-4,'bx',0,'by',4));
 u:=v->'barriers'->0;
 v:=public.avatar_campaign('map_barrier_save',jsonb_build_object('id',cid,'scene_id',v->>'scene_id','kind','door','wall_id',u->>'id','wall_revision',u->'revision','ax',0,'ay',1,'bx',0,'by',-1));
 if jsonb_array_length(v->'barriers')<>3 then raise exception 'Wall split failed';end if;
end $$;
rollback;
