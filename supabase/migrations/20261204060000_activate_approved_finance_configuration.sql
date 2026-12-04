create table if not exists public.finance_configuration_activations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  version text not null,
  activated_by uuid not null references auth.users(id),
  activated_at timestamptz not null default now(),
  accounts_created integer not null default 0,
  mappings_created integer not null default 0,
  constraint finance_configuration_activations_org_version_key unique (organization_id, version)
);

alter table public.finance_configuration_activations enable row level security;

create policy finance_configuration_activations_read
on public.finance_configuration_activations for select to authenticated
using (public.is_org_member(organization_id) and public.has_org_role(organization_id, array['company_admin','finance_officer','accountant','auditor']));

create policy finance_configuration_activations_insert
on public.finance_configuration_activations for insert to authenticated
with check (activated_by = (select auth.uid()) and public.has_org_role(organization_id, array['company_admin','finance_officer']));

grant select, insert on public.finance_configuration_activations to authenticated;

create policy accounting_mappings_activate_insert
on public.accounting_account_mappings for insert to authenticated
with check (created_by = (select auth.uid()) and public.has_org_role(organization_id, array['company_admin','finance_officer']));

create or replace function public.activate_approved_finance_configuration(p_organization_id uuid)
returns jsonb language plpgsql security invoker set search_path = public, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_coa jsonb; v_mappings jsonb; v_policy jsonb;
  v_coa_version text; v_mapping_version text; v_policy_version text;
  v_accounts_created integer := 0; v_mappings_created integer := 0; v_existing_count integer;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if not public.has_org_role(p_organization_id, array['company_admin','finance_officer']) then
    raise exception 'Only a Company Admin or Finance Officer may activate finance configuration';
  end if;
  if exists (select 1 from public.finance_configuration_activations where organization_id=p_organization_id) then
    return jsonb_build_object('status','already_activated');
  end if;

  select proposal,version into v_coa,v_coa_version from public.finance_configuration_signoffs
   where organization_id=p_organization_id and configuration_type='chart_of_accounts' and status='approved'
   order by decided_at desc nulls last,submitted_at desc limit 1;
  select proposal,version into v_mappings,v_mapping_version from public.finance_configuration_signoffs
   where organization_id=p_organization_id and configuration_type='account_mappings' and status='approved'
   order by decided_at desc nulls last,submitted_at desc limit 1;
  select proposal,version into v_policy,v_policy_version from public.finance_configuration_signoffs
   where organization_id=p_organization_id and configuration_type='opening_balance_policy' and status='approved'
   order by decided_at desc nulls last,submitted_at desc limit 1;

  if v_coa is null or v_mappings is null or v_policy is null then raise exception 'All three finance proposals must be approved before activation'; end if;
  if v_coa_version is distinct from v_mapping_version or v_coa_version is distinct from v_policy_version then
    raise exception 'Approved finance proposals must use the same version';
  end if;
  if jsonb_typeof(v_coa->'accounts') <> 'array' or jsonb_array_length(v_coa->'accounts')=0
     or jsonb_typeof(v_mappings->'mappings') <> 'array' or jsonb_array_length(v_mappings->'mappings')=0
     or jsonb_typeof(v_policy->'rules') <> 'array' or jsonb_array_length(v_policy->'rules')=0 then
    raise exception 'Approved proposal payload is incomplete';
  end if;

  if exists (
    select 1 from jsonb_to_recordset(v_coa->'accounts') as a(code text,name text,type text,normal text,control boolean)
    join public.chart_of_accounts c on c.organization_id=p_organization_id and c.account_code=a.code
    where c.account_name<>a.name or c.account_type<>a.type or c.normal_balance<>a.normal
       or c.is_control_account<>coalesce(a.control,false)
  ) then raise exception 'An existing account code conflicts with the approved Chart of Accounts; resolve it before activation'; end if;

  insert into public.chart_of_accounts
    (organization_id,account_code,account_name,account_type,normal_balance,is_control_account,is_system_account,is_active,allow_manual_posting,description,created_by)
  select p_organization_id,a.code,a.name,a.type,a.normal,coalesce(a.control,false),true,true,not coalesce(a.control,false),
    'Activated from approved finance configuration '||v_coa_version,v_user
  from jsonb_to_recordset(v_coa->'accounts') as a(code text,name text,type text,normal text,control boolean)
  on conflict (organization_id,account_code) do nothing;
  get diagnostics v_accounts_created = row_count;

  if exists (
    select 1 from jsonb_to_recordset(v_mappings->'mappings') as m(key text,code text)
    left join public.chart_of_accounts c on c.organization_id=p_organization_id and c.account_code=m.code
    where c.id is null
  ) then raise exception 'An approved account mapping references an account code that is not installed'; end if;

  if exists (
    select 1 from jsonb_to_recordset(v_mappings->'mappings') as m(key text,code text)
    join public.accounting_account_mappings am on am.organization_id=p_organization_id and am.mapping_key=m.key
    join public.chart_of_accounts c on c.id=am.account_id where c.account_code<>m.code
  ) then raise exception 'An existing account mapping conflicts with the approved mapping; resolve it before activation'; end if;

  insert into public.accounting_account_mappings(organization_id,mapping_key,account_id,created_by)
  select p_organization_id,m.key,c.id,v_user
  from jsonb_to_recordset(v_mappings->'mappings') as m(key text,code text)
  join public.chart_of_accounts c on c.organization_id=p_organization_id and c.account_code=m.code
  on conflict (organization_id,mapping_key) do nothing;
  get diagnostics v_mappings_created = row_count;

  select count(*) into v_existing_count
  from jsonb_to_recordset(v_mappings->'mappings') as m(key text,code text)
  join public.accounting_account_mappings am on am.organization_id=p_organization_id and am.mapping_key=m.key
  join public.chart_of_accounts c on c.organization_id=p_organization_id and c.id=am.account_id and c.account_code=m.code;
  if v_existing_count<>jsonb_array_length(v_mappings->'mappings') then raise exception 'Not all approved account mappings were installed correctly'; end if;

  insert into public.finance_configuration_activations(organization_id,version,activated_by,accounts_created,mappings_created)
  values(p_organization_id,v_coa_version,v_user,v_accounts_created,v_mappings_created);

  return jsonb_build_object('status','activated','version',v_coa_version,'accounts_created',v_accounts_created,
    'mappings_created',v_mappings_created,'opening_balance_policy','approved_not_posted');
end;
$function$;

revoke all on function public.activate_approved_finance_configuration(uuid) from public,anon;
grant execute on function public.activate_approved_finance_configuration(uuid) to authenticated;
