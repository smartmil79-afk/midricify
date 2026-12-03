alter policy "authenticated users can create organizations" on public.organizations
  with check ((select auth.uid()) = created_by);

alter policy "members can view workspace profiles" on public.profiles
  using (
    (id = (select auth.uid())) OR
    exists (
      select 1
      from public.organization_memberships mine
      join public.organization_memberships theirs
        on theirs.organization_id = mine.organization_id
      where mine.user_id = (select auth.uid())
        and mine.status = 'active'
        and theirs.user_id = profiles.id
        and theirs.status = 'active'
    )
  );

alter policy "users can update own profile" on public.profiles
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

alter policy "members view memberships" on public.organization_memberships
  using (is_org_member(organization_id) or user_id = (select auth.uid()));

alter policy "authenticated can read permission catalog" on public.permissions
  using ((select auth.uid()) is not null);

alter policy "authenticated can read role permissions" on public.role_permissions
  using ((select auth.uid()) is not null);

alter policy "members add request comments" on public.purchase_request_comments
  with check (is_org_member(organization_id) and author_id = (select auth.uid()));

alter policy "members add request attachments" on public.purchase_request_attachments
  with check (is_org_member(organization_id) and uploaded_by = (select auth.uid()));
