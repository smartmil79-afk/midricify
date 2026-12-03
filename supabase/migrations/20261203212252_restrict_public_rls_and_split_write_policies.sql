do $$
declare r record;
begin
  -- ERP data must never be accessible to anonymous API callers.
  for r in
    select c.relname as table_name, p.polname as policy_name
    from pg_policy p
    join pg_class c on c.oid=p.polrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and 0 = any(p.polroles)
  loop
    execute format('alter policy %I on public.%I to authenticated', r.policy_name, r.table_name);
  end loop;

  -- ALL policies also apply to SELECT and overlap with member-read policies.
  -- Preserve their write semantics as separate INSERT/UPDATE/DELETE policies.
  for r in
    select c.relname as table_name, p.polname as policy_name,
           coalesce(pg_get_expr(p.polqual,p.polrelid),'true') as using_expr,
           coalesce(pg_get_expr(p.polwithcheck,p.polrelid),
                    pg_get_expr(p.polqual,p.polrelid),'true') as check_expr,
           (select string_agg(quote_ident(rolname), ', ' order by rolname)
              from pg_roles where oid = any(p.polroles)) as role_list
    from pg_policy p
    join pg_class c on c.oid=p.polrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and p.polcmd='*'
  loop
    execute format('drop policy %I on public.%I', r.policy_name, r.table_name);
    execute format('create policy %I on public.%I for insert to %s with check (%s)',
                   left(r.policy_name,48)||'_ins', r.table_name, r.role_list, r.check_expr);
    execute format('create policy %I on public.%I for update to %s using (%s) with check (%s)',
                   left(r.policy_name,47)||'_upd', r.table_name, r.role_list, r.using_expr, r.check_expr);
    execute format('create policy %I on public.%I for delete to %s using (%s)',
                   left(r.policy_name,48)||'_del', r.table_name, r.role_list, r.using_expr);
  end loop;
end $$;

-- Remove exact duplicate/redundant SELECT policies.
drop policy if exists "members can read departments" on public.departments;
drop policy if exists "members can view memberships" on public.organization_memberships;
drop policy if exists "users can view own profile" on public.profiles;
