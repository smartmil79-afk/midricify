-- Correct department-scoped purchase request approvals and functional-currency AP settlement journals.
-- Prepared on the test branch only. Do not apply until migration history reconciliation is complete.

create or replace function public.submit_purchase_request(
  p_title text,
  p_justification text,
  p_department_id uuid,
  p_needed_by date,
  p_currency_code text,
  p_items jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_user uuid := auth.uid();
  v_org uuid;
  v_req uuid;
  v_counter bigint;
  v_number text;
  v_total numeric(18,2) := 0;
  v_item jsonb;
  v_qty numeric;
  v_price numeric;
  v_allocated numeric(18,2);
  v_committed numeric(18,2);
  v_actual numeric(18,2);
  v_pending numeric(18,2);
  v_available numeric(18,2);
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_title,''))) < 3 then raise exception 'Request title is required'; end if;
  if length(trim(coalesce(p_justification,''))) < 5 then raise exception 'Please provide a justification'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) < 1 then raise exception 'Add at least one request item'; end if;

  if nullif(current_setting('midricify.active_organization_id', true), '') is null
     and (select count(*) from public.organization_memberships where user_id=v_user and status='active') <> 1 then
    raise exception 'Explicit workspace context required for multi-organization users';
  end if;
  select organization_id into v_org
  from public.organization_memberships
  where user_id=v_user and status='active'
    and (organization_id = nullif(current_setting('midricify.active_organization_id', true), '')::uuid
         or nullif(current_setting('midricify.active_organization_id', true), '') is null)
  order by created_at limit 1;
  if v_org is null then raise exception 'Workspace membership required'; end if;

  if p_department_id is null or not exists (
    select 1 from public.departments where id=p_department_id and organization_id=v_org and is_active
  ) then raise exception 'Select a valid active department'; end if;

  perform 1 from public.departments where id=p_department_id and organization_id=v_org for update;
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := coalesce((v_item->>'quantity')::numeric,0);
    v_price := coalesce((v_item->>'estimated_unit_price')::numeric,0);
    if v_qty <= 0 or v_price < 0 then raise exception 'Invalid item quantity or price'; end if;
    if length(trim(coalesce(v_item->>'description',''))) < 2 then raise exception 'Item description is required'; end if;
    v_total := v_total + (v_qty * v_price);
  end loop;

  select coalesce(sum(b.allocated_amount),0) into v_allocated
  from public.department_budgets b
  where b.organization_id=v_org and b.department_id=p_department_id and b.status='active'
    and coalesce(p_needed_by,current_date) between b.period_start and b.period_end;
  if v_allocated <= 0 then raise exception 'Your department has no active budget allocation for the requested date. Please contact Finance.'; end if;

  select coalesce(sum(s.committed_amount),0),coalesce(sum(s.actual_spend),0)
  into v_committed,v_actual
  from public.department_budgets b
  join public.budget_commitment_summary s on s.budget_id=b.id
  where b.organization_id=v_org and b.department_id=p_department_id and b.status='active'
    and coalesce(p_needed_by,current_date) between b.period_start and b.period_end;

  select coalesce(sum(pr.subtotal),0) into v_pending
  from public.purchase_requests pr
  where pr.organization_id=v_org and pr.department_id=p_department_id and pr.status='submitted'
    and pr.created_at::date between (
      select min(period_start) from public.department_budgets
      where organization_id=v_org and department_id=p_department_id and status='active'
        and coalesce(p_needed_by,current_date) between period_start and period_end
    ) and (
      select max(period_end) from public.department_budgets
      where organization_id=v_org and department_id=p_department_id and status='active'
        and coalesce(p_needed_by,current_date) between period_start and period_end
    );

  v_available := v_allocated-v_committed-v_actual-v_pending;
  if v_available <= 0 then raise exception 'Your department has exhausted its budget allocation. New purchase requests are blocked. Please contact Finance.'; end if;
  if v_total > v_available then
    raise exception 'This request exceeds your department''s remaining budget of % %.',to_char(v_available,'FM999,999,999,990.00'),upper(coalesce(nullif(p_currency_code,''),'NGN'));
  end if;

  update public.organizations set request_counter=request_counter+1 where id=v_org returning request_counter into v_counter;
  v_number := 'PR-'||to_char(now(),'YYYY')||'-'||lpad(v_counter::text,5,'0');

  insert into public.purchase_requests(
    organization_id,request_number,requester_id,department_id,title,justification,needed_by,currency_code,status
  ) values (
    v_org,v_number,v_user,p_department_id,trim(p_title),trim(p_justification),p_needed_by,
    upper(coalesce(nullif(p_currency_code,''),'NGN')),'submitted'
  ) returning id into v_req;

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    v_price := (v_item->>'estimated_unit_price')::numeric;
    insert into public.purchase_request_items(request_id,description,quantity,unit,estimated_unit_price)
    values(v_req,trim(v_item->>'description'),v_qty,coalesce(nullif(v_item->>'unit',''),'unit'),v_price);
  end loop;
  update public.purchase_requests set subtotal=v_total where id=v_req;

  insert into public.purchase_request_approvals(
    request_id,organization_id,step_number,approver_role,status,department_id
  ) values(v_req,v_org,1,'department_head','pending',p_department_id);

  insert into public.audit_logs(organization_id,actor_id,action,entity_type,entity_id,metadata)
  values(v_org,v_user,'purchase_request.submitted','purchase_request',v_req::text,
    jsonb_build_object('request_number',v_number,'subtotal',v_total,'budget_available_before_request',v_available,'department_id',p_department_id));
  return v_req;
end;
$function$;

create or replace function public.decide_purchase_request(
  p_request_id uuid,
  p_decision text,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_user uuid:=auth.uid();
  v_req public.purchase_requests%rowtype;
  v_org uuid;
  v_membership public.organization_memberships%rowtype;
  v_pending public.purchase_request_approvals%rowtype;
  v_next_role text;
  v_next_step int;
  v_status text;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
  select * into v_req from public.purchase_requests where id=p_request_id for update;
  if not found then raise exception 'Request not found'; end if;
  v_org:=v_req.organization_id;
  select * into v_membership from public.organization_memberships
  where organization_id=v_org and user_id=v_user and status='active';
  if not found then raise exception 'You are not a member of this workspace'; end if;

  select * into v_pending from public.purchase_request_approvals
  where request_id=p_request_id and status='pending'
  order by step_number limit 1 for update;
  if not found then raise exception 'No pending approval step'; end if;

  if v_membership.role<>'company_admin' and v_membership.role<>v_pending.approver_role then
    raise exception 'You do not have the required approver role';
  end if;
  if v_pending.approver_role='department_head'
     and v_membership.role<>'company_admin'
     and (v_req.department_id is null
          or v_membership.department_id is distinct from v_req.department_id
          or v_pending.department_id is distinct from v_req.department_id) then
    raise exception 'Department Head approval is restricted to the request department';
  end if;
  if v_pending.department_id is not null and v_membership.role<>'company_admin'
     and v_membership.department_id is distinct from v_pending.department_id then
    raise exception 'This approval is restricted to the request department';
  end if;

  update public.purchase_request_approvals
  set status=p_decision,approver_id=v_user,decision_note=nullif(trim(coalesce(p_note,'')),''),
      decided_at=now(),department_id=coalesce(department_id,v_req.department_id)
  where id=v_pending.id;

  if p_decision='rejected' then
    update public.purchase_requests set status='rejected',updated_at=now() where id=p_request_id;
    v_status:='rejected';
  else
    if v_pending.approver_role='department_head' and v_req.subtotal>100000 then v_next_role:='finance_officer';
    elsif v_pending.approver_role in ('department_head','finance_officer') and v_req.subtotal>1000000 then v_next_role:='executive_approver';
    else v_next_role:=null; end if;

    if v_next_role is not null then
      select coalesce(max(step_number),0)+1 into v_next_step
      from public.purchase_request_approvals where request_id=p_request_id;
      insert into public.purchase_request_approvals(
        request_id,organization_id,step_number,approver_role,status,department_id
      ) values(p_request_id,v_org,v_next_step,v_next_role,'pending',v_req.department_id);
      update public.purchase_requests set status='under_review',updated_at=now() where id=p_request_id;
      v_status:='under_review';
    else
      update public.purchase_requests set status='approved',updated_at=now() where id=p_request_id;
      v_status:='approved';
    end if;
  end if;

  insert into public.audit_logs(organization_id,actor_id,action,entity_type,entity_id,metadata)
  values(v_org,v_user,'purchase_request.'||p_decision,'purchase_request',p_request_id::text,
    jsonb_build_object('note',p_note,'new_status',v_status,'approval_step',v_pending.step_number,'department_id',v_req.department_id));
  return jsonb_build_object('status',v_status,'request_id',p_request_id);
end;
$function$;

create or replace function public.gl_post_ap_payment()
returns trigger
language plpgsql
security definer
set search_path = public, accounting_private
as $function$
declare
  inv public.ap_invoices%rowtype;
  org public.organizations%rowtype;
  payable uuid; cash uuid; fx_gain uuid; fx_loss uuid; fy uuid; per uuid;
  seq bigint; jid uuid; rate numeric(20,8); invoice_rate numeric(20,8);
  cash_base numeric(20,2); liability_base numeric(20,2); delta numeric(20,2); paid_before numeric(20,2);
  u uuid:=auth.uid();
begin
  select * into inv from public.ap_invoices
  where id=new.invoice_id and organization_id=new.organization_id for update;
  if not found then raise exception 'AP invoice not found for payment'; end if;
  select * into org from public.organizations where id=new.organization_id;
  rate:=coalesce(new.exchange_rate_to_base,0);
  invoice_rate:=coalesce(inv.exchange_rate_to_base,0);
  if rate<=0 or invoice_rate<=0 then raise exception 'Valid settlement and invoice exchange rates are required'; end if;
  if upper(inv.currency_code)=upper(org.base_currency) and rate<>1 then
    raise exception 'Base-currency payment exchange rate must equal 1';
  end if;

  select account_id into payable from public.accounting_account_mappings where organization_id=new.organization_id and mapping_key='ap_control';
  select account_id into cash from public.accounting_account_mappings where organization_id=new.organization_id and mapping_key='ap_cash';
  select account_id into fx_gain from public.accounting_account_mappings where organization_id=new.organization_id and mapping_key='ap_fx_gain';
  select account_id into fx_loss from public.accounting_account_mappings where organization_id=new.organization_id and mapping_key='ap_fx_loss';
  if payable is null or cash is null then raise exception 'Configure AP control and cash mappings before payment'; end if;

  select id into fy from public.accounting_fiscal_years
  where organization_id=new.organization_id and new.payment_date between start_date and end_date and status='open' for share;
  if fy is null then raise exception 'No open fiscal year for AP payment date'; end if;
  select id into per from public.accounting_periods
  where organization_id=new.organization_id and fiscal_year_id=fy
    and new.payment_date between start_date and end_date and status='open' for share;
  if per is null then raise exception 'No open accounting period for AP payment date'; end if;
  if exists(select 1 from public.journal_entries where organization_id=new.organization_id
            and source_module='ap_payment' and source_key=new.id::text) then
    raise exception 'AP payment journal already exists';
  end if;

  -- Each partial settlement relieves the proportional invoice carrying value.
  -- Calculate AP carrying-value relief cumulatively so rounding is absorbed by
  -- the final instalment and the invoice carrying amount is fully cleared.
  select coalesce(sum(amount),0) into paid_before
  from public.ap_invoice_payments
  where invoice_id=new.invoice_id and id<>new.id;

  -- Keep the trigger as the final integrity boundary even if a payment row is
  -- inserted outside the normal RPC. The RPC also locks the invoice and checks
  -- the outstanding balance before inserting.
  if inv.status<>'approved' then
    raise exception 'Only approved AP invoices can receive payments';
  end if;
  if new.amount<=0 or paid_before+new.amount>inv.total then
    raise exception 'Payment exceeds the outstanding AP invoice balance';
  end if;

  cash_base:=round(new.amount*rate,2);
  liability_base:=
    round(least(inv.total,paid_before+new.amount)*invoice_rate,2)
    - round(least(inv.total,paid_before)*invoice_rate,2);
  delta:=cash_base-liability_base;
  if delta>0 and fx_loss is null then raise exception 'Configure realised FX loss mapping before settlement'; end if;
  if delta<0 and fx_gain is null then raise exception 'Configure realised FX gain mapping before settlement'; end if;

  insert into public.accounting_sequences values(new.organization_id,fy,0) on conflict do nothing;
  update public.accounting_sequences set last_value=last_value+1
  where organization_id=new.organization_id and fiscal_year_id=fy returning last_value into seq;

  -- Settlement journals are functional-currency journals. Original invoice/payment
  -- currency and settlement FX rate remain on the AP invoice/payment source records.
  insert into public.journal_entries(
    organization_id,journal_number,posting_date,fiscal_year_id,period_id,description,
    currency_code,exchange_rate_to_base,source_module,source_key,created_by
  ) values(
    new.organization_id,'PAY-'||to_char(new.payment_date,'YYYY')||'-'||lpad(seq::text,6,'0'),
    new.payment_date,fy,per,'AP payment '||new.payment_reference,
    upper(org.base_currency),1,'ap_payment',new.id::text,coalesce(u,new.recorded_by)
  ) returning id into jid;

  insert into public.journal_entry_lines(
    organization_id,journal_entry_id,line_number,account_id,description,debit,credit,debit_base,credit_base
  ) values
    (new.organization_id,jid,1,payable,'Reduce AP at invoice carrying rate',liability_base,0,liability_base,0),
    (new.organization_id,jid,2,cash,'Cash or bank at settlement rate',0,cash_base,0,cash_base);

  if delta>0 then
    insert into public.journal_entry_lines(
      organization_id,journal_entry_id,line_number,account_id,description,debit,credit,debit_base,credit_base
    ) values(new.organization_id,jid,3,fx_loss,'Realised foreign exchange loss',delta,0,delta,0);
  elsif delta<0 then
    insert into public.journal_entry_lines(
      organization_id,journal_entry_id,line_number,account_id,description,debit,credit,debit_base,credit_base
    ) values(new.organization_id,jid,3,fx_gain,'Realised foreign exchange gain',0,abs(delta),0,abs(delta));
  end if;

  perform accounting_private.post_system_journal(jid);
  return new;
end;
$function$;
