create or replace function public.decide_finance_configuration(
  p_signoff_id uuid,
  p_decision text,
  p_note text default null
) returns void
language plpgsql
security invoker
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

  -- Read under the SELECT policy first. SELECT FOR UPDATE would also require
  -- the UPDATE policy and hide a submitter's own row before the explicit check.
  select * into v_signoff
  from public.finance_configuration_signoffs
  where id = p_signoff_id;

  if not found then raise exception 'Finance configuration proposal not found'; end if;
  if not public.has_org_role(v_signoff.organization_id,array['company_admin','finance_officer']) then
    raise exception 'Only Company Admins or Finance Officers may approve finance configuration';
  end if;
  if v_signoff.status <> 'pending' then raise exception 'This proposal has already been decided'; end if;
  if v_signoff.submitted_by = v_user then raise exception 'The submitter cannot approve or reject their own proposal'; end if;

  update public.finance_configuration_signoffs
  set status = p_decision,
      decided_by = v_user,
      decided_at = now(),
      decision_note = nullif(trim(p_note),'')
  where id = p_signoff_id
    and status = 'pending';

  if not found then raise exception 'This proposal has already been decided'; end if;
end;
$$;

revoke all on function public.decide_finance_configuration(uuid,text,text) from public, anon;
grant execute on function public.decide_finance_configuration(uuid,text,text) to authenticated;