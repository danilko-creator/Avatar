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

 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));
 if v->>'grid'<>'square' or jsonb_array_length(v->'tokens')<>0 then raise exception 'Default map invalid';end if;
 perform public.avatar_campaign('map_grid',jsonb_build_object('id',cid,'revision',0,'grid','hex'));
 perform public.avatar_campaign('map_image',jsonb_build_object('id',cid,'revision',1,'image','data:image/png;base64,aGVsbG8=','x',-5,'y',-3,'w',20,'h',15));
 perform public.avatar_campaign('map_image_transform',jsonb_build_object('id',cid,'revision',2,'x',-4,'y',-2,'w',25,'h',16));
 perform set_config('request.jwt.claim.sub',p::text,true);
 v:=public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','player','subject',p,'x',1.5,'y',2.5));
 if jsonb_array_length(v->'tokens')<>1 or v#>>'{tokens,0,movable}'<>'true' or v->>'grid'<>'hex' or (v->>'image_w')::numeric<>25 then raise exception 'Own map token or background missing: %',v;end if;
 enemy:=v#>>'{tokens,0,id}';
 v:=public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',enemy,'revision',0,'x',4.5,'y',5.5,'image_version',1));
 if v?'image' or (v#>>'{tokens,0,x}')::numeric<>4.5 then raise exception 'Token movement or image caching failed';end if;
 denied:=false;begin perform public.avatar_campaign('map_grid',jsonb_build_object('id',cid,'revision',3,'grid','square'));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Player changed grid';end if;
 denied:=false;begin perform public.avatar_campaign('map_place',jsonb_build_object('id',cid,'kind','player','subject',q,'x',0,'y',0));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Player impersonated token';end if;
 perform set_config('request.jwt.claim.sub',q::text,true);
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));if v#>>'{tokens,0,movable}'<>'false' then raise exception 'Peer token incorrectly movable';end if;
 denied:=false;begin perform public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',enemy,'revision',1,'x',0,'y',0));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Peer moved token';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 v:=public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',enemy,'revision',1,'x',-1,'y',2));if (v#>>'{tokens,0,x}')::numeric<>-1 then raise exception 'GM move failed';end if;
 denied:=false;begin perform public.avatar_campaign('map_move',jsonb_build_object('id',cid,'token_id',enemy,'revision',1,'x',3,'y',3));exception when others then if sqlerrm='MAP_CONFLICT' then denied:=true;else raise;end if;end;if not denied then raise exception 'Stale drag accepted';end if;
 perform public.avatar_campaign('map_remove',jsonb_build_object('id',cid,'token_id',enemy,'revision',2));
 v:=public.avatar_campaign('map_view',jsonb_build_object('id',cid));if jsonb_array_length(v->'tokens')<>0 then raise exception 'Token removal failed';end if;
 perform public.avatar_campaign('archive',jsonb_build_object('id',cid));
 denied:=false;begin perform public.avatar_campaign('map_grid',jsonb_build_object('id',cid,'revision',3,'grid','square'));exception when others then if sqlerrm='CAMPAIGN_ARCHIVED' then denied:=true;else raise;end if;end;if not denied then raise exception 'Archived map editable';end if;
end $$;
rollback;
