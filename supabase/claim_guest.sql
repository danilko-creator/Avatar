CREATE OR REPLACE FUNCTION public.avatar_claim_guest(guest_characters jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  me uuid := auth.uid();
  result jsonb;
begin
  if me is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if guest_characters is null or jsonb_typeof(guest_characters) <> 'array' then
    raise exception 'Expected character array' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(guest_characters) as g(value)
      where jsonb_typeof(g.value) <> 'object' or coalesce(g.value->>'id','') = '') then
    raise exception 'Invalid character ID' using errcode = '22023';
  end if;
  insert into public.avatar_character_sheets(owner, characters)
    values (me, '[]'::jsonb) on conflict (owner) do nothing;
  select characters into result from public.avatar_character_sheets where owner = me for update;
  result := result || coalesce((
    select jsonb_agg(d.value order by d.ordinality)
    from (
      select distinct on (g.value->>'id') g.value, g.ordinality
      from jsonb_array_elements(guest_characters) with ordinality as g(value, ordinality)
      where not exists (select 1 from jsonb_array_elements(result) as c(value) where c.value->>'id' = g.value->>'id')
      order by g.value->>'id', g.ordinality
    ) d
  ), '[]'::jsonb);
  update public.avatar_character_sheets set characters = result where owner = me;
  return result;
end;
$function$

revoke execute on function public.avatar_claim_guest(jsonb) from public, anon;
grant execute on function public.avatar_claim_guest(jsonb) to authenticated;
