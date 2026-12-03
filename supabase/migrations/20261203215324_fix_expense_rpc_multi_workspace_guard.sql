do $$
declare
  v_definition text;
  v_updated text;
begin
  v_definition := pg_get_functiondef('public.create_expense_request(uuid,uuid,text,text,text,text,numeric,text,date,text)'::regprocedure);
  v_updated := regexp_replace(
    v_definition,
    '<>[[:space:]]*1 then[[:space:]]*raise exception ''Exactly one active workspace membership is required''',
    '< 1 then raise exception ''An active workspace membership is required''',
    'n'
  );
  if v_updated = v_definition then
    raise exception 'Expected single-workspace guard was not found in create_expense_request';
  end if;
  execute v_updated;
end;
$$;