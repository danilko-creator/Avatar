-- Synthetic accounts only, transaction rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data) values
('cccccccc-cccc-4ccc-8ccc-ccccccccccc1','authenticated','authenticated','avatar-items-gm@example.invalid','{}'),
('cccccccc-cccc-4ccc-8ccc-ccccccccccc2','authenticated','authenticated','avatar-items-a@example.invalid','{}'),
('cccccccc-cccc-4ccc-8ccc-ccccccccccc3','authenticated','authenticated','avatar-items-b@example.invalid','{}');
insert into public.avatar_character_sheets(owner,characters) values
('cccccccc-cccc-4ccc-8ccc-ccccccccccc1','[{"id":"custom-sword","recordKind":"items","name":"Sword","damage":"1d8","effect":"Magic","properties":"Sharp","notes":"SECRET","unexpected":"SECRET"},{"id":"book-sword","recordKind":"items","name":"Book sword","bookItemId":"sword"}]'),
('cccccccc-cccc-4ccc-8ccc-ccccccccccc2','[{"id":"hero-a","recordKind":"player","name":"A","inventory":[],"gold":20}]'),
('cccccccc-cccc-4ccc-8ccc-ccccccccccc3','[{"id":"hero-b","recordKind":"player","name":"B","inventory":[],"gold":5}]');
set local role authenticated;
do $$
declare gm uuid:='cccccccc-cccc-4ccc-8ccc-ccccccccccc1'; p uuid:='cccccccc-cccc-4ccc-8ccc-ccccccccccc2'; q uuid:='cccccccc-cccc-4ccc-8ccc-ccccccccccc3';
 cid uuid; code text; tid uuid; v jsonb; h jsonb; args jsonb; rejected boolean;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"Items test"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',q::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p));
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',q));
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','hero-a'));
 perform set_config('request.jwt.claim.sub',q::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','hero-b'));
 args:=jsonb_build_object('id',cid,'user_id',p,'item_id','custom-sword','quantity',2,'request_id',gen_random_uuid());
 rejected:=false;
 begin perform public.avatar_campaign('grant_item',args);exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Player could grant items';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('grant_item',args);
 perform public.avatar_campaign('grant_item',args);
 perform public.avatar_campaign('grant_item',jsonb_build_object('id',cid,'user_id',q,'item_id','book-sword','quantity',1,'request_id',gen_random_uuid()));
 perform set_config('request.jwt.claim.sub',p::text,true);
 select characters->0 into h from public.avatar_character_sheets where owner=p;
 if jsonb_array_length(h->'inventory')<>1 or h#>>'{inventory,0,qty}' is distinct from '2' or h#>>'{inventory,0,customDefinition,damage}' is distinct from '1d8' or h#>>'{inventory,0,customDefinition,effect}' is distinct from 'Magic' or (h#>'{inventory,0,customDefinition}')?|array['notes','unexpected'] then raise exception 'Custom grant integrity/duplicate/private fields failed';end if;
 perform public.avatar_campaign('offer_gold',jsonb_build_object('id',cid,'user_id',q,'quantity',7));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));tid:=(v->'trades'->0->>'id')::uuid;
 perform set_config('request.jwt.claim.sub',q::text,true);
 select characters->0 into h from public.avatar_character_sheets where owner=q;
 if h#>>'{inventory,0,itemId}' is distinct from 'sword' then raise exception 'Book item reference lost';end if;
 perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',tid));
 select characters->0 into h from public.avatar_character_sheets where owner=q;
 if h->>'gold' is distinct from '12' then raise exception 'Recipient gold incorrect';end if;
 rejected:=false;
 begin perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',tid));exception when others then if sqlerrm='TRADE_UNAVAILABLE' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Gold duplicated';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 select characters->0 into h from public.avatar_character_sheets where owner=p;
 if h->>'gold' is distinct from '13' then raise exception 'Sender gold incorrect';end if;
 rejected:=false;
 begin perform public.avatar_campaign('offer_gold',jsonb_build_object('id',cid,'user_id',q,'quantity',14));exception when others then if sqlerrm='INSUFFICIENT_GOLD' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Insufficient balance allowed';end if;
 -- Recheck funds on acceptance, not merely on offer.
 perform public.avatar_campaign('offer_gold',jsonb_build_object('id',cid,'user_id',q,'quantity',10));
 perform public.avatar_campaign('offer_gold',jsonb_build_object('id',cid,'user_id',q,'quantity',10));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 select jsonb_agg(j order by j->>'id') into v from jsonb_array_elements(v->'trades') j where j->>'status'='pending';
 if jsonb_array_length(v)<>2 then raise exception 'Expected two pending transfers';end if;
 perform set_config('request.jwt.claim.sub',q::text,true);
 perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',v->0->>'id'));
 rejected:=false;
 begin perform public.avatar_campaign('accept',jsonb_build_object('id',cid,'trade_id',v->1->>'id'));exception when others then if sqlerrm='INSUFFICIENT_GOLD' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Overspending concurrent offers allowed';end if;
end $$;
rollback;
