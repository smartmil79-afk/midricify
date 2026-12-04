revoke all on public.finance_configuration_signoffs from anon, authenticated;
grant select on public.finance_configuration_signoffs to authenticated;
grant insert (organization_id,configuration_type,version,proposal,submitted_by) on public.finance_configuration_signoffs to authenticated;
grant update (status,decided_by,decided_at,decision_note) on public.finance_configuration_signoffs to authenticated;

create policy finance_configuration_signoffs_submit
on public.finance_configuration_signoffs
for insert to authenticated
with check (
  submitted_by = (select auth.uid())
  and public.has_org_role(organization_id,array['company_admin','finance_officer'])
);

create policy finance_configuration_signoffs_decide
on public.finance_configuration_signoffs
for update to authenticated
using (
  status = 'pending'
  and submitted_by <> (select auth.uid())
  and public.has_org_role(organization_id,array['company_admin','finance_officer'])
)
with check (
  status in ('approved','rejected')
  and decided_by = (select auth.uid())
  and decided_at is not null
  and public.has_org_role(organization_id,array['company_admin','finance_officer'])
);

create or replace function public.submit_finance_configuration_proposal(
  p_organization_id uuid,p_configuration_type text,p_version text,p_proposal jsonb
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare v_user uuid := auth.uid(); v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_configuration_type not in ('chart_of_accounts','account_mappings','opening_balance_policy') then raise exception 'Invalid finance configuration type'; end if;
  if coalesce(trim(p_version),'')='' or p_proposal is null or jsonb_typeof(p_proposal)<>'object' then raise exception 'A version and proposal snapshot are required'; end if;
  if not public.has_org_role(p_organization_id,array['company_admin','finance_officer']) then raise exception 'Only Company Admins or Finance Officers may submit finance configuration'; end if;
  insert into public.finance_configuration_signoffs(organization_id,configuration_type,version,proposal,submitted_by)
  values(p_organization_id,p_configuration_type,p_version,p_proposal,v_user)
  on conflict(organization_id,configuration_type,version) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.finance_configuration_signoffs
    where organization_id=p_organization_id and configuration_type=p_configuration_type and version=p_version;
  end if;
  return v_id;
end;
$$;

create or replace function public.decide_finance_configuration(
  p_signoff_id uuid,p_decision text,p_note text default null
) returns void
language plpgsql
security invoker
set search_path = public
as $$
declare v_user uuid := auth.uid(); v_signoff public.finance_configuration_signoffs%rowtype;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
  if p_decision='rejected' and coalesce(length(trim(p_note)),0)<5 then raise exception 'A reason of at least five characters is required when rejecting'; end if;
  select * into v_signoff from public.finance_configuration_signoffs where id=p_signoff_id for update;
  if not found then raise exception 'Finance configuration proposal not found'; end if;
  if not public.has_org_role(v_signoff.organization_id,array['company_admin','finance_officer']) then raise exception 'Only Company Admins or Finance Officers may approve finance configuration'; end if;
  if v_signoff.status<>'pending' then raise exception 'This proposal has already been decided'; end if;
  if v_signoff.submitted_by=v_user then raise exception 'The submitter cannot approve or reject their own proposal'; end if;
  update public.finance_configuration_signoffs
  set status=p_decision,decided_by=v_user,decided_at=now(),decision_note=nullif(trim(p_note),'')
  where id=p_signoff_id and status='pending';
end;
$$;

revoke all on function public.submit_finance_configuration_proposal(uuid,text,text,jsonb) from public,anon;
revoke all on function public.decide_finance_configuration(uuid,text,text) from public,anon;
grant execute on function public.submit_finance_configuration_proposal(uuid,text,text,jsonb) to authenticated;
grant execute on function public.decide_finance_configuration(uuid,text,text) to authenticated;
