create or replace function public.create_purchase_order(
  p_request_id uuid,
  p_vendor_id uuid,
  p_delivery_address text,
  p_delivery_date date,
  p_payment_terms text,
  p_notes text,
  p_exchange_rate_to_base numeric
) returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_po_id uuid;
  v_currency text;
  v_base_currency text;
begin
  if auth.uid() is null then
    raise exception 'Sign in required';
  end if;

  if p_exchange_rate_to_base is null
     or p_exchange_rate_to_base <= 0
     or p_exchange_rate_to_base::text in ('NaN','Infinity','-Infinity') then
    raise exception 'A positive finite exchange rate is required';
  end if;

  select r.currency_code, o.base_currency
    into v_currency, v_base_currency
  from public.purchase_requests r
  join public.organizations o on o.id=r.organization_id
  where r.id=p_request_id;

  if not found then
    raise exception 'Purchase request not found';
  end if;

  if upper(v_currency)=upper(v_base_currency) and p_exchange_rate_to_base<>1 then
    raise exception 'Base-currency purchase orders must use an exchange rate of 1';
  end if;

  v_po_id := public.create_purchase_order(
    p_request_id,p_vendor_id,p_delivery_address,p_delivery_date,p_payment_terms,p_notes
  );

  update public.purchase_orders
  set exchange_rate_to_base=p_exchange_rate_to_base, updated_at=now()
  where id=v_po_id;

  return v_po_id;
end;
$function$;