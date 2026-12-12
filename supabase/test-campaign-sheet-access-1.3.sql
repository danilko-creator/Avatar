-- Transactional test; only synthetic accounts, all changes rolled back.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data) values
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1','authenticated','authenticated','avatar-sheet-gm@example.invalid','{}'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2','authenticated','authenticated','avatar-sheet-player@example.invalid','{}'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3','authenticated','authenticated','avatar-sheet-peer@example.invalid','{}');
insert into public.avatar_character_sheets(owner,characters) values
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2','[{"id":"sheet-a","recordKind":"player","name":"A","classId":"water","level":3,"mainSub":"water-0","secondSub":"","appearance":"Blue coat","portrait":"","hp":15,"resource":5,"stats":{"str":10},"skills":{},"inventory":[],"custom":[],"notes":"private"},{"id":"other-sheet","name":"Unlinked"}]'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3','[{"id":"sheet-b","recordKind":"player","name":"B","classId":"earth","level":3,"hp":10,"resource":4,"stats":{"str":10},"skills":{},"inventory":[],"custom":[]}]');
set local role authenticated;
do $$
declare gm uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1'; p uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2'; q uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3';
 cid uuid; code text; v jsonb; h jsonb; original jsonb; changed jsonb; rejected boolean; own jsonb;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"Sheet access test"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',q::text,true);
 perform public.avatar_campaign('join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',p));
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',q));
 perform set_config('request.jwt.claim.sub',p::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','sheet-a'));
 perform set_config('request.jwt.claim.sub',q::text,true);
 perform public.avatar_campaign('bind',jsonb_build_object('id',cid,'character_id','sheet-b'));
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 select j->'hero' into h from jsonb_array_elements(v->'members') j where j->>'user_id'=p::text;
 if h is null or h->>'appearance' is distinct from 'Blue coat' or h->>'mainSub' is distinct from 'water-0' or not(h?'portrait') or h?|array['hp','resource','inventory','stats','notes','skills','custom'] then raise exception 'Public hero privacy failed';end if;
 rejected:=false;
 begin perform public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Peer read full hero';end if;
 rejected:=false;
 begin perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',h,'replacement',h));exception when others then if sqlerrm='ACCESS_DENIED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Peer updated another hero';end if;
 perform set_config('request.jwt.claim.sub',p::text,true);
 original:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 if original->>'hp' is distinct from '15' or original->>'notes' is distinct from 'private' then raise exception 'Owner full view missing';end if;
 changed:=original||'{"hp":12,"appearance":"New coat"}';
 perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',original,'replacement',changed));
 perform set_config('request.jwt.claim.sub',gm::text,true);
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 if h is distinct from changed then raise exception 'GM cannot see updated sheet';end if;
 rejected:=false;
 begin perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',original,'replacement',original));exception when others then if sqlerrm='SHEET_CONFLICT' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Stale GM edit overwritten';end if;
 perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',h,'replacement',h||'{"hp":8}'));
 perform set_config('request.jwt.claim.sub',p::text,true);
 select characters into own from public.avatar_character_sheets where owner=p;
 if own#>>'{0,hp}' is distinct from '8' or own#>>'{1,id}' is distinct from 'other-sheet' then raise exception 'Canonical owner sheet not preserved';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('archive',jsonb_build_object('id',cid));
 h:=public.avatar_campaign('sheet_read',jsonb_build_object('id',cid,'user_id',p));
 rejected:=false;
 begin perform public.avatar_campaign('sheet_update',jsonb_build_object('id',cid,'user_id',p,'expected',h,'replacement',h));exception when others then if sqlerrm='CAMPAIGN_ARCHIVED' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Archived sheet writable';end if;
end $$;
rollback;
