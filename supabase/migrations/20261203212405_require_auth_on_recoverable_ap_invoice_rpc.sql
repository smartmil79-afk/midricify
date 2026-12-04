create or replace function public.create_ap_invoice(
  p_po_id uuid,
  p_invoice_number text,
  p_invoice_date date,
  p_due_date date,
  p_tax numeric,
  p_notes text,
  p_items jsonb,
  p_recoverable_tax numeric
) returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_invoice_id uuid;
  v_recoverable numeric := coalesce(p_recoverable_tax, 0);
begin
  if auth.uid() is null then
    raise exception 'Sign in required';
  end if;

  if v_recoverable < 0 or v_recoverable > greatest(coalesce(p_tax, 0), 0) then
    raise exception 'Recoverable input tax must be between zero and the invoice tax amount';
  end if;

  v_invoice_id := public.create_ap_invoice(
    p_po_id, p_invoice_number, p_invoice_date, p_due_date,
    p_tax, p_notes, p_items
  );

  update public.ap_invoices
  set recoverable_tax_amount = v_recoverable
  where id = v_invoice_id;

  return v_invoice_id;
end;
$function$;
