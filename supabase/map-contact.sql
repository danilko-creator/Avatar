do $patch$
declare src text;
begin
 select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action' and md5(prosrc)='0fc7e97e48f1b10a42c43359d09ccbd7';
 src:=replace(src,'declare m avatar_private.campaign_maps%rowtype;', 'declare frac_lo numeric; frac_hi numeric; frac_mid numeric; clipped jsonb; m avatar_private.campaign_maps%rowtype;');
 src:=replace(src,'prevx:=t.x;prevy:=t.y;', 'prevx:=t.x;prevy:=t.y; clipped:=''[]''::jsonb;');
 src:=replace(src,$old$if not avatar_private.lighting_clear(prevx,prevy,a,b,segs) then raise exception 'MAP_BLOCKED';end if;$old$,$new$if not avatar_private.lighting_clear(prevx,prevy,a,b,segs) then
      if args->'stop_at_wall' is distinct from 'true'::jsonb then raise exception 'MAP_BLOCKED';end if;
      -- A hidden or recently changed obstacle can be missing from the local projection.
      frac_lo:=0; frac_hi:=1;
      for i in 1..28 loop
       frac_mid:=(frac_lo+frac_hi)/2;
       xx:=round(prevx+(a-prevx)*frac_mid,4); yy:=round(prevy+(b-prevy)*frac_mid,4);
       if avatar_private.lighting_clear(prevx,prevy,xx,yy,segs) and not exists(
        select 1 from unnest(segs) edge where
        (lseg(point(prevx::float8,prevy::float8),point(xx::float8,yy::float8)) <-> edge)+0.0000001 < least(0.4::float8,point(prevx::float8,prevy::float8) <-> edge)
       ) then frac_lo:=frac_mid; else frac_hi:=frac_mid;end if;
      end loop;
      xx:=round(prevx+(a-prevx)*frac_lo,4); yy:=round(prevy+(b-prevy)*frac_lo,4);
      if not avatar_private.lighting_clear(prevx,prevy,xx,yy,segs) then xx:=prevx;yy:=prevy;end if;
      if v_route<>'[]'::jsonb then
       if xx<>prevx or yy<>prevy then clipped:=clipped||jsonb_build_array(jsonb_build_object('x',xx,'y',yy));end if;
       v_route:=case when jsonb_array_length(clipped)>1 then clipped else '[]'::jsonb end;
       select round(coalesce(sum(case when grid_kind='hex' then greatest(abs(dx-dy/sqrt(3::numeric)),abs(2*dy/sqrt(3::numeric)),abs(dx+dy/sqrt(3::numeric))) else greatest(abs(dx),abs(dy)) end)*5,0),1) into v_feet from (select (j->>'x')::numeric-lag((j->>'x')::numeric) over(order by ord) dx,(j->>'y')::numeric-lag((j->>'y')::numeric) over(order by ord) dy from jsonb_array_elements(v_route) with ordinality z(j,ord)) steps;
      end if;
      exit;
     end if;
     if v_route<>'[]'::jsonb then clipped:=clipped||jsonb_build_array(p);end if;$new$);
 if strpos(src,'frac_lo numeric')=0 or strpos(src,'stop_at_wall')=0 then raise exception 'Unexpected map version';end if;
 execute src;
end $patch$;