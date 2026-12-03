'use server';

import { createClient } from '@/lib/supabase/server';
import { getWorkspaceContext } from '@/lib/workspace';
import { revalidatePath } from 'next/cache';
import { FINANCE_PROPOSALS, FINANCE_PROPOSAL_VERSION } from '@/lib/finance-proposals';

type ProposalType = keyof typeof FINANCE_PROPOSALS;
const approverRoles = ['company_admin', 'finance_officer'];

export async function submitFinanceConfigurationProposal(formData: FormData) {
  const type = String(formData.get('configuration_type') ?? '') as ProposalType;
  if (!Object.prototype.hasOwnProperty.call(FINANCE_PROPOSALS, type)) return { error: 'Invalid finance proposal.' };
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) return { error: 'Select an active workspace and sign in.' };
  if (!approverRoles.includes(ctx.membership.role)) return { error: 'Only Company Admins or Finance Officers can submit finance proposals.' };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc('submit_finance_configuration_proposal', {
    p_organization_id: ctx.organization.id,
    p_configuration_type: type,
    p_version: FINANCE_PROPOSAL_VERSION,
    p_proposal: FINANCE_PROPOSALS[type]
  });
  if (error) return { error: error.message };
  revalidatePath('/accounting/configuration');
  return { success: true, id: data };
}

export async function decideFinanceConfiguration(formData: FormData) {
  const id = String(formData.get('signoff_id') ?? '');
  const decision = String(formData.get('decision') ?? '');
  const note = String(formData.get('decision_note') ?? '').trim();
  if (!id || !['approved', 'rejected'].includes(decision)) return { error: 'Invalid approval decision.' };
  if (decision === 'rejected' && note.length < 5) return { error: 'Provide a reason of at least five characters when rejecting.' };
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) return { error: 'Select an active workspace and sign in.' };
  if (!approverRoles.includes(ctx.membership.role)) return { error: 'Only Company Admins or Finance Officers can approve or reject.' };
  const supabase = await createClient();
  const { error } = await supabase.rpc('decide_finance_configuration', {
    p_signoff_id: id,
    p_decision: decision,
    p_note: note || null
  });
  if (error) return { error: error.message };
  revalidatePath('/accounting/configuration');
  return { success: true };
}
