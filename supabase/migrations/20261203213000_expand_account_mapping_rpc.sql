create or replace function public.set_accounting_account_mapping(
  p_organization_id uuid,
  p_mapping_key text,
  p_account_id uuid
) returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  a public.chart_of_accounts%rowtype;
begin
  if auth.uid() is null
     or not public.has_org_permission(p_organization_id,'finance.account_mapping.manage') then
    raise exception 'Account mapping permission required';
  end if;

  if p_mapping_key not in (
    'ap_expense','ap_control','ap_cash','ap_input_tax','ap_grni',
    'ap_inventory','ap_fx_gain','ap_fx_loss','ap_purchase_price_variance'
  ) then
    raise exception 'Unsupported account mapping';
  end if;

  select * into a
  from public.chart_of_accounts
  where id=p_account_id
    and organization_id=p_organization_id
    and is_active;

  if not found then
    raise exception 'Active account in this organization is required';
  end if;

  if a.is_control_account and p_mapping_key <> 'ap_control' then
    raise exception 'Only the AP control mapping may use a control account';
  end if;

  if p_mapping_key='ap_expense' and a.account_type not in ('expense','cost_of_sales') then
    raise exception 'AP expense mapping requires an expense or cost-of-sales account';
  elsif p_mapping_key='ap_control' and (a.account_type<>'liability' or not a.is_control_account) then
    raise exception 'AP control mapping requires a liability control account';
  elsif p_mapping_key='ap_cash' and a.account_type<>'asset' then
    raise exception 'Cash mapping requires an asset account';
  elsif p_mapping_key='ap_input_tax' and a.account_type<>'asset' then
    raise exception 'AP input-tax mapping requires an asset account';
  elsif p_mapping_key='ap_grni' and a.account_type<>'liability' then
    raise exception 'GRNI mapping requires a liability account';
  elsif p_mapping_key='ap_inventory' and a.account_type<>'asset' then
    raise exception 'Inventory mapping requires an asset account';
  elsif p_mapping_key='ap_fx_gain' and a.account_type<>'other_income' then
    raise exception 'FX gain mapping requires an other-income account';
  elsif p_mapping_key='ap_fx_loss' and a.account_type<>'other_expense' then
    raise exception 'FX loss mapping requires an other-expense account';
  elsif p_mapping_key='ap_purchase_price_variance' and a.account_type not in ('expense','cost_of_sales') then
    raise exception 'Purchase price variance mapping requires an expense or cost-of-sales account';
  end if;

  insert into public.accounting_account_mappings
    (organization_id,mapping_key,account_id,created_by,updated_at)
  values
    (p_organization_id,p_mapping_key,p_account_id,auth.uid(),now())
  on conflict(organization_id,mapping_key)
  do update set account_id=excluded.account_id,
                created_by=excluded.created_by,
                updated_at=now();
end;
$function$;