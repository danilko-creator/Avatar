-- Apply only after the consent form has been deployed.
create table avatar_private.registration_consents (
  user_id uuid primary key references auth.users(id) on delete cascade,
  accepted_at timestamptz not null default now(),
  version text not null,
  wording text not null
);
alter table avatar_private.registration_consents enable row level security;
revoke all on avatar_private.registration_consents from public, anon, authenticated;
create function avatar_private.record_registration_consent()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.email is not null and new.raw_app_meta_data->>'provider'='email'
    and new.invited_at is null and not coalesce(new.is_anonymous,false) then
    if new.raw_user_meta_data->'personal_data_consent' is distinct from 'true'::jsonb
      or new.raw_user_meta_data->>'consent_version' is distinct from 'registration-v1' then
      raise exception 'REGISTRATION_CONSENT_REQUIRED';
    end if;
    insert into avatar_private.registration_consents(user_id,version,wording)
    values(new.id,'registration-v1','Я даю согласие на обработку моих персональных данных (имени игрока и адреса электронной почты) для создания и обслуживания аккаунта.');
  end if;
  return new;
end $$;
revoke all on function avatar_private.record_registration_consent() from public, anon, authenticated;
create trigger avatar_registration_consent after insert on auth.users
for each row execute function avatar_private.record_registration_consent();
