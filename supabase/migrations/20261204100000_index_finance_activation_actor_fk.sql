-- Cover the remaining foreign-key lookup identified by the Supabase performance advisor.
create index if not exists finance_configuration_activations_activated_by_fk_idx
  on public.finance_configuration_activations (activated_by);