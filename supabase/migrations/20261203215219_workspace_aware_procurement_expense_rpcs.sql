
create or replace function public.set_active_workspace_context(p_organization_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_organization_id is null or not exists (
    select 1 from public.organization_memberships
    where organization_id = p_organization_id
      and user_id = auth.uid()
      and status = 'active'
  ) then
    raise exception 'Active membership in the selected workspace is required';
  end if;
  perform set_config('midricify.active_organization_id', p_organization_id::text, true);
end;
$$;

do $$
declare
  v_signature text;
  v_oid oid;
  v_definition text;
  v_updated text;
  v_signatures text[] := array[
    'public.create_department_budget(uuid,text,integer,date,date,numeric,text,text)',
    'public.create_expense_request(uuid,uuid,text,text,text,text,numeric,text,date,text)',
    'public.save_purchase_request_draft(uuid,text,text,uuid,date,text,jsonb)',
    'public.submit_purchase_request(text,text,uuid,date,text,jsonb)'
  ];
begin
  foreach v_signature in array v_signatures loop
    v_oid := to_regprocedure(v_signature);
    if v_oid is null then raise exception 'Expected workspace RPC not found: %', v_signature; end if;
    v_definition := pg_get_functiondef(v_oid);
    v_updated := replace(
      v_definition,
      ' <> 1 then raise exception ''Exactly one active workspace membership is required''',
      ' < 1 then raise exception ''An active workspace membership is required'''
    );
    v_updated := regexp_replace(
      v_updated,
      'where user_id[[:space:]]*=[[:space:]]*v_user and status[[:space:]]*=[[:space:]]*''active''',
      'where user_id=v_user and status=''active'' and (organization_id = nullif(current_setting(''midricify.active_organization_id'', true), '''')::uuid or nullif(current_setting(''midricify.active_organization_id'', true), '''') is null)',
      'g'
    );
    if position('midricify.active_organization_id' in v_updated) = 0 then
      raise exception 'Could not safely patch workspace selection in %', v_signature;
    end if;
    execute v_updated;
  end loop;
end;
$$;

create or replace function public.create_department_budget_for_workspace(
  p_organization_id uuid,
  p_department_id uuid,
  p_name text,
  p_year integer,
  p_start date,
  p_end date,
  p_amount numeric,
  p_currency text,
  p_budget_type text
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform public.set_active_workspace_context(p_organization_id);
  return public.create_department_budget(
    p_department_id,p_name,p_year,p_start,p_end,p_amount,p_currency,p_budget_type
  );
end;
$$;

create or replace function public.create_expense_request_for_workspace(
  p_organization_id uuid,
  p_department_id uuid,
  p_budget_id uuid,
  p_category text,
  p_title text,
  p_description text,
  p_supplier_name text,
  p_amount numeric,
  p_currency_code text,
  p_expense_date date,
  p_receipt_url text
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform public.set_active_workspace_context(p_organization_id);
  return public.create_expense_request(
    p_department_id,p_budget_id,p_category,p_title,p_description,p_supplier_name,
    p_amount,p_currency_code,p_expense_date,p_receipt_url
  );
end;
$$;

create or replace function public.save_purchase_request_draft_for_workspace(
  p_organization_id uuid,
  p_request_id uuid,
  p_title text,
  p_justification text,
  p_department_id uuid,
  p_needed_by date,
  p_currency_code text,
  p_items jsonb
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform public.set_active_workspace_context(p_organization_id);
  return public.save_purchase_request_draft(
    p_request_id,p_title,p_justification,p_department_id,p_needed_by,p_currency_code,p_items
  );
end;
$$;

create or replace function public.submit_purchase_request_for_workspace(
  p_organization_id uuid,
  p_title text,
  p_justification text,
  p_department_id uuid,
  p_needed_by date,
  p_currency_code text,
  p_items jsonb
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform public.set_active_workspace_context(p_organization_id);
  return public.submit_purchase_request(
    p_title,p_justification,p_department_id,p_needed_by,p_currency_code,p_items
  );
end;
$$;

revoke all on function public.set_active_workspace_context(uuid) from public, anon;
revoke all on function public.create_department_budget_for_workspace(uuid,uuid,text,integer,date,date,numeric,text,text) from public, anon;
revoke all on function public.create_expense_request_for_workspace(uuid,uuid,uuid,text,text,text,text,numeric,text,date,text) from public, anon;
revoke all on function public.save_purchase_request_draft_for_workspace(uuid,uuid,text,text,uuid,date,text,jsonb) from public, anon;
revoke all on function public.submit_purchase_request_for_workspace(uuid,text,text,uuid,date,text,jsonb) from public, anon;
grant execute on function public.set_active_workspace_context(uuid) to authenticated;
grant execute on function public.create_department_budget_for_workspace(uuid,uuid,text,integer,date,date,numeric,text,text) to authenticated;
grant execute on function public.create_expense_request_for_workspace(uuid,uuid,uuid,text,text,text,text,numeric,text,date,text) to authenticated;
grant execute on function public.save_purchase_request_draft_for_workspace(uuid,uuid,text,text,uuid,date,text,jsonb) to authenticated;
grant execute on function public.submit_purchase_request_for_workspace(uuid,text,text,uuid,date,text,jsonb) to authenticated;
