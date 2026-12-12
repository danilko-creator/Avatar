-- Run ONLY in an isolated test database after campaigns-1.3-staging.sql.
-- No existing accounts are used. All synthetic test data is rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1','authenticated','authenticated','avatar-test-master@example.invalid','{"name":"Test GM"}'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2','authenticated','authenticated','avatar-test-player@example.invalid','{"name":"Test Player"}'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3','authenticated','authenticated','avatar-test-player2@example.invalid','{"name":"Test Player 2"}'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4','authenticated','authenticated','avatar-test-outsider@example.invalid','{}');
insert into public.avatar_character_sheets(owner,characters) values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2','[{"id":"hero1","recordKind":"player","name":"Hero 1","inventory":[{"id":"item1","name":"Sword","qty":3,"customDefinition":{"name":"Sword","damage":"1d8","properties":["test"]}}],"gold":5,"xp":0}]'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3','[{"id":"hero2","recordKind":"player","name":"Hero 2","inventory":[],"gold":0,"xp":0}]');
set local role authenticated;
do $$
declare
 gm uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1'; p1 uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2'; p2 uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3'; outsider uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4';
 cid uuid; invite text; tid uuid; v jsonb; old_sheet jsonb; current_sheet jsonb; rejected boolean;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"Network integration test"}')->>'id')::uuid;
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));invite:=v->>'code';
 if invite is null then raise exception 'No invite code';end if;
 perform public.avatar_campaign('record',jsonb_build_object('id',cid,'kind','notes','name','Secret GM note','visibility','private'));
 perform set_config('request.jwt.claim.sub',p1::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',invite));
 rejected:=false;
 begin perform public.avatar_campaign('view',jsonb_build_object('id',cid));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Unapproved player can read campaign';end if;
 perform set_config('request.jwt.claim.sub',p2::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',invite));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p1));
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p2));
 perform set_config('request.jwt.claim.sub',p1::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','hero1'));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if v->>'code' is not null or v->'records'<>'[]'::jsonb then raise exception 'Private data leaked';end if;
 select characters into old_sheet from public.avatar_character_sheets where owner=p1;
 perform set_config('request.jwt.claim.sub',p2::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','hero2'));
 perform set_config('request.jwt.claim.sub',p1::text,true);
 perform public.avatar_campaign('offer',jsonb_build_object('id',cid,'user_id',p2,'item_id','item1','quantity',2));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));tid:=(v->'trades'->0->>'id')::uuid;
 rejected:=false;
 begin perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',tid));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Sender accepted their own trade';end if;
 perform set_config('request.jwt.claim.sub',p2::text,true);
 perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',tid));
 select characters into current_sheet from public.avatar_character_sheets where owner=p2;
 if current_sheet#>>'{0,inventory,0,qty}' is distinct from '2' or current_sheet#>>'{0,inventory,0,customDefinition,damage}' is distinct from '1d8' then raise exception 'Item metadata or quantity lost';end if;
 rejected:=false;
 begin perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',tid));exception when others then if sqlerrm='TRADE_UNAVAILABLE' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Trade was accepted twice';end if;
 perform set_config('request.jwt.claim.sub',p1::text,true);
 select characters into current_sheet from public.avatar_character_sheets where owner=p1;
 if current_sheet#>>'{0,inventory,0,qty}' is distinct from '1' then raise exception 'Sender inventory was not debited';end if;
 rejected:=false;
 begin perform public.avatar_save_sheets(old_sheet,old_sheet);exception when others then if sqlerrm='SHEET_CONFLICT' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Stale sheet overwritten';end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 rejected:=false;
 begin perform public.avatar_campaign('view',jsonb_build_object('id',cid));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Outsider read campaign';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('reward',jsonb_build_object('id',cid,'user_id',p2,'xp',100,'gold',20));
 perform set_config('request.jwt.claim.sub',p2::text,true);
 select characters into current_sheet from public.avatar_character_sheets where owner=p2;
 if current_sheet#>>'{0,xp}' is distinct from '100' or current_sheet#>>'{0,gold}' is distinct from '20' then raise exception 'Reward not persisted';end if;
 raise notice 'Campaign integration assertions passed';
end $$;
rollback;
