create table if not exists public.finance_configuration_signoffs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  configuration_type text not null check (configuration_type in ('chart_of_accounts','account_mappings','opening_balance_policy')),
  version text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  proposal jsonb not null,
  submitted_by uuid not null references auth.users(id),
  submitted_at timestamptz not null default now(),
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  decision_note text,
  created_at timestamptz not null default now(),
  unique (organization_id, configuration_type, version),
  check ((status = 'pending' and decided_by is null and decided_at is null) or (status in ('approved','rejected') and decided_by is not null and decided_at is not null))
);

create index if not exists finance_configuration_signoffs_org_type_date_idx
  on public.finance_configuration_signoffs (organization_id, configuration_type, submitted_at desc);

alter table public.finance_configuration_signoffs enable row level security;
revoke all on public.finance_configuration_signoffs from anon, authenticated;
grant select on public.finance_configuration_signoffs to authenticated;

create policy finance_configuration_signoffs_read
on public.finance_configuration_signoffs
for select to authenticated
using (
  public.is_org_member(organization_id)
  and public.has_org_role(organization_id, array['company_admin','finance_officer','accountant','auditor'])
);

create or replace function public.submit_finance_configuration_proposal(
  p_organization_id uuid,
  p_configuration_type text,
  p_version text,
  p_proposal jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_configuration_type not in ('chart_of_accounts','account_mappings','opening_balance_policy') then
    raise exception 'Invalid finance configuration type';
  end if;
  if coalesce(trim(p_version),'') = '' or p_proposal is null or jsonb_typeof(p_proposal) <> 'object' then
    raise exception 'A version and proposal snapshot are required';
  end if;
  if not public.has_org_role(p_organization_id, array['company_admin','finance_officer']) then
    raise exception 'Only Company Admins or Finance Officers may submit finance configuration';
  end if;

  insert into public.finance_configuration_signoffs
    (organization_id, configuration_type, version, proposal, submitted_by)
  values
    (p_organization_id, p_configuration_type, p_version, p_proposal, v_user)
  on conflict (organization_id, configuration_type, version) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id
    from public.finance_configuration_signoffs
    where organization_id = p_organization_id
      and configuration_type = p_configuration_type
      and version = p_version;
  end if;

  return v_id;
end;
$$;

create or replace function public.decide_finance_configuration(
  p_signoff_id uuid,
  p_decision text,
  p_note text default null
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_signoff public.finance_configuration_signoffs%rowtype;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
  if p_decision = 'rejected' and coalesce(length(trim(p_note)),0) < 5 then
    raise exception 'A reason of at least five characters is required when rejecting';
  end if;

  select * into v_signoff
  from public.finance_configuration_signoffs
  where id = p_signoff_id
  for update;

  if not found then raise exception 'Finance configuration proposal not found'; end if;
  if not public.has_org_role(v_signoff.organization_id, array['company_admin','finance_officer']) then
    raise exception 'Only Company Admins or Finance Officers may approve finance configuration';
  end if;
  if v_signoff.status <> 'pending' then raise exception 'This proposal has already been decided'; end if;
  if v_signoff.submitted_by = v_user then raise exception 'The submitter cannot approve or reject their own proposal'; end if;

  update public.finance_configuration_signoffs
  set status = p_decision,
      decided_by = v_user,
      decided_at = now(),
      decision_note = nullif(trim(p_note),'')
  where id = p_signoff_id and status = 'pending';

  insert into public.audit_logs
    (organization_id, actor_id, action, entity_type, entity_id, metadata)
  values
    (v_signoff.organization_id, v_user, 'finance.configuration.' || p_decision,
     'finance_configuration_signoff', p_signoff_id::text,
     jsonb_build_object('configuration_type',v_signoff.configuration_type,
                        'version',v_signoff.version,
                        'submitted_by',v_signoff.submitted_by,
                        'decision_note',nullif(trim(p_note),'')));
end;
$$;

revoke all on function public.submit_finance_configuration_proposal(uuid,text,text,jsonb) from public, anon;
revoke all on function public.decide_finance_configuration(uuid,text,text) from public, anon;
grant execute on function public.submit_finance_configuration_proposal(uuid,text,text,jsonb) to authenticated;
grant execute on function public.decide_finance_configuration(uuid,text,text) to authenticated;
