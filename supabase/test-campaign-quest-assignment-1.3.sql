-- Synthetic users; no persistent changes.
begin;
insert into auth.users(id,aud,role,email,raw_user_meta_data)
select ('dddddddd-dddd-4ddd-8ddd-ddddddddddd'||n)::uuid,'authenticated','authenticated','avatar-quest-test-'||n||'@example.invalid','{}'::jsonb from generate_series(1,5) n;
set local role authenticated;
do $$
declare gm uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd1'; a uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd2'; b uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd3'; c uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd4'; late uuid:='dddddddd-dddd-4ddd-8ddd-ddddddddddd5'; cid uuid; other_cid uuid; code text; v jsonb; names text[]; qid uuid; u uuid; denied boolean;
begin
 perform set_config('request.jwt.claim.sub',gm::text,true);
 cid:=(public.avatar_campaign('create','{"name":"Quest test"}')->>'id')::uuid;
 code:=public.avatar_campaign('view',jsonb_build_object('id',cid))->>'code';
 foreach u in array array[a,b,c,late] loop
  perform set_config('request.jwt.claim.sub',u::text,true);
  perform public.avatar_campaign('join',jsonb_build_object('code',code));
 end loop;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 foreach u in array array[a,b,c] loop
  perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',u));
 end loop;
 perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','All','scope','all'));
 perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','Only A','scope','selected','assignees',jsonb_build_array(a)));
 perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','A and C','scope','selected','assignees',jsonb_build_array(a,c)));
 perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','Draft','scope','private'));
 denied:=false;
 begin perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','Invalid','scope','selected','assignees',jsonb_build_array(late)));exception when others then if sqlerrm='INVALID_ASSIGNEES' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Pending member accepted as recipient';end if;
 denied:=false;
 begin perform public.avatar_campaign('quest_create',jsonb_build_object('id',cid,'name','Empty','scope','selected','assignees','[]'::jsonb));exception when others then if sqlerrm='INVALID_ASSIGNEES' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Empty selection accepted';end if;
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if jsonb_array_length(v->'records')<>4 then raise exception 'GM cannot see all quests';end if;
 select (j->>'id')::uuid into qid from jsonb_array_elements(v->'records') j where j->>'name'='Only A';
 foreach u in array array[a,b,c] loop
  perform set_config('request.jwt.claim.sub',u::text,true);
  v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
  select array_agg(j->>'name' order by j->>'name') into names from jsonb_array_elements(v->'records') j;
  if names is distinct from (case when u=a then array['A and C','All','Only A'] when u=b then array['All'] else array['A and C','All'] end) then raise exception 'Quest visibility incorrect';end if;
 end loop;
 denied:=false;
 begin perform public.avatar_campaign('quest_assign',jsonb_build_object('id',cid,'record_id',qid,'scope','all'));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Player could assign quest';end if;
 denied:=false;
 begin perform public.avatar_campaign('record',jsonb_build_object('id',cid,'kind','quests','name','Unauthorized','visibility','public'));exception when others then if sqlerrm='ACCESS_DENIED' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Player could use legacy quest creation';end if;
 perform set_config('request.jwt.claim.sub',gm::text,true);
 perform public.avatar_campaign('quest_assign',jsonb_build_object('id',cid,'record_id',qid,'scope','selected','assignees',jsonb_build_array(b)));
 perform public.avatar_campaign('approve',jsonb_build_object('id',cid,'user_id',late));
 perform public.avatar_campaign('finish',jsonb_build_object('id',cid,'record_id',qid));
 perform set_config('request.jwt.claim.sub',a::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if exists(select 1 from jsonb_array_elements(v->'records') j where j->>'id'=qid::text) then raise exception 'Removed recipient still sees quest';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if not exists(select 1 from jsonb_array_elements(v->'records') j where j->>'id'=qid::text and j->>'status'='done') then raise exception 'New recipient cannot see completed quest';end if;
 perform set_config('request.jwt.claim.sub',late::text,true);
 v:=public.avatar_campaign('view',jsonb_build_object('id',cid));
 if v->'records'<>'[]'::jsonb then raise exception 'Late participant automatically received old quests';end if;
end $$;
rollback;
