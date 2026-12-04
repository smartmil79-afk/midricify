create or replace function public.record_ap_payment(
  p_invoice_id uuid,
  p_reference text,
  p_date date,
  p_amount numeric,
  p_method text,
  p_notes text,
  p_exchange_rate numeric
) returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_user uuid:=auth.uid();
  v_inv public.ap_invoices%rowtype;
  v_paid numeric;
  v_payment uuid;
  v_rate numeric:=coalesce(p_exchange_rate,0);
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  select * into v_inv from public.ap_invoices where id=p_invoice_id for update;
  if not found or not public.is_org_member(v_inv.organization_id) then raise exception 'Invoice not found or unauthorized'; end if;
  if not public.has_org_role(v_inv.organization_id,array['company_admin','finance_officer','accountant']) then raise exception 'Payment recording permission required'; end if;
  if v_inv.status not in ('approved','paid') then raise exception 'Invoice must be approved before payment'; end if;
  if coalesce(trim(p_reference),'')=''
     or p_amount is null or p_amount<=0 or p_amount::text in ('NaN','Infinity','-Infinity')
     or v_rate<=0 or v_rate::text in ('NaN','Infinity','-Infinity') then
    raise exception 'Payment reference, positive amount and valid finite exchange rate are required';
  end if;
  if upper(v_inv.currency_code)=(select upper(base_currency) from public.organizations where id=v_inv.organization_id) and v_rate<>1 then
    raise exception 'Base-currency payment exchange rate must equal 1';
  end if;
  select coalesce(sum(amount),0) into v_paid from public.ap_invoice_payments where invoice_id=p_invoice_id;
  if v_paid+p_amount>v_inv.total then raise exception 'Payment exceeds outstanding balance'; end if;
  insert into public.ap_invoice_payments(organization_id,invoice_id,payment_reference,payment_date,amount,method,notes,recorded_by,exchange_rate_to_base)
  values(v_inv.organization_id,p_invoice_id,trim(p_reference),coalesce(p_date,current_date),p_amount,nullif(trim(p_method),''),nullif(trim(p_notes),''),v_user,v_rate)
  returning id into v_payment;
  select coalesce(sum(amount),0) into v_paid from public.ap_invoice_payments where invoice_id=p_invoice_id;
  if v_paid>=v_inv.total then update public.ap_invoices set status='paid',updated_at=now() where id=p_invoice_id; end if;
  insert into public.audit_logs(organization_id,actor_id,action,entity_type,entity_id,metadata)
  values(v_inv.organization_id,v_user,'ap_invoice.payment_recorded','ap_invoice',p_invoice_id::text,
    jsonb_build_object('reference',p_reference,'amount',p_amount,'total_paid',v_paid,'settlement_exchange_rate',v_rate));
  return v_payment;
end;
$function$;

create or replace function public.record_ap_payment(
  p_invoice_id uuid,
  p_reference text,
  p_date date,
  p_amount numeric,
  p_method text,
  p_notes text
) returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_currency text;
  v_base_currency text;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  select i.currency_code,o.base_currency into v_currency,v_base_currency
  from public.ap_invoices i
  join public.organizations o on o.id=i.organization_id
  where i.id=p_invoice_id;
  if not found then raise exception 'Invoice not found or unauthorized'; end if;
  if upper(v_currency)<>upper(v_base_currency) then
    raise exception 'Settlement exchange rate is required for foreign-currency payments';
  end if;
  return public.record_ap_payment(p_invoice_id,p_reference,p_date,p_amount,p_method,p_notes,1);
end;
$function$;