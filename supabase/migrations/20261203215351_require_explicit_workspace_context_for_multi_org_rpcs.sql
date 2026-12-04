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
    v_definition := pg_get_functiondef(v_oid);
    v_updated := regexp_replace(
      v_definition,
      'if \(select count\(\*\) from public\.organization_memberships.*?\) < 1 then[[:space:]]*raise exception ''An active workspace membership is required'';',
      'if nullif(current_setting(''midricify.active_organization_id'', true), '''') is null and (select count(*) from public.organization_memberships where user_id=v_user and status=''active'') <> 1 then raise exception ''Explicit workspace context required for multi-organization users'';',
      'n'
    );
    if v_updated = v_definition then
      raise exception 'Could not safely replace workspace guard in %', v_signature;
    end if;
    execute v_updated;
  end loop;
end;
$$;