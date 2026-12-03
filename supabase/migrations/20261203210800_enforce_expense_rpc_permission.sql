-- Keep the database RPC permission boundary aligned with the server action.
-- Expense creation is intentionally restricted to finance.manage, matching
-- createExpenseRequestAction in the application layer.
create or replace function public.create_expense_request(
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
)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
 v_user uuid:=auth.uid();
 v_org uuid;
 v_id uuid;
 v_no text;
 v_count integer;
begin
 if v_user is null then raise exception 'Sign in required'; end if;
 if (select count(*) from public.organization_memberships where user_id=v_user and status='active') <> 1 then
  raise exception 'Exactly one active workspace membership is required';
 end if;
 select organization_id into v_org from public.organization_memberships
 where user_id=v_user and status='active' order by created_at limit 1;
 if v_org is null then raise exception 'Active workspace membership required'; end if;
 if not public.has_org_permission(v_org,'finance.manage') then
  raise exception 'Finance management permission required';
 end if;
 if p_category not in ('operating','software_subscription','services','travel','utilities','other') then
  raise exception 'Invalid expense category';
 end if;
 if length(trim(coalesce(p_title,'')))<3 or length(trim(coalesce(p_description,'')))<5 or p_amount is null or p_amount<=0 then
  raise exception 'Enter a title, description and positive amount';
 end if;
 if p_department_id is not null and not exists(
  select 1 from public.departments where id=p_department_id and organization_id=v_org and is_active
 ) then raise exception 'Invalid department'; end if;
 if p_budget_id is not null and not exists(
  select 1 from public.department_budgets where id=p_budget_id and organization_id=v_org
   and status='active' and (department_id is null or department_id=p_department_id)
 ) then raise exception 'Selected budget is not active or does not match the department'; end if;
 perform 1 from public.organizations where id=v_org for update;
 select count(*)+1 into v_count from public.expense_requests
 where organization_id=v_org and date_part('year',created_at)=date_part('year',now());
 v_no:='EX-'||to_char(now(),'YYYY')||'-'||lpad(v_count::text,5,'0');
 insert into public.expense_requests(
  organization_id,expense_number,requester_id,department_id,budget_id,category,title,description,
  supplier_name,amount,currency_code,expense_date,receipt_url
 ) values(
  v_org,v_no,v_user,p_department_id,p_budget_id,p_category,trim(p_title),trim(p_description),
  nullif(trim(coalesce(p_supplier_name,'')),''),p_amount,
  upper(coalesce(nullif(p_currency_code,''),'NGN')),coalesce(p_expense_date,current_date),
  nullif(trim(coalesce(p_receipt_url,'')),'')
 ) returning id into v_id;
 insert into public.audit_logs(organization_id,actor_id,action,entity_type,entity_id,metadata)
 values(v_org,v_user,'expense.submitted','expense_request',v_id::text,
  jsonb_build_object('expense_number',v_no,'amount',p_amount,'category',p_category));
 return v_id;
end;
$function$;
