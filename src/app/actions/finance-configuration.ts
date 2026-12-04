'use server';

import { createClient } from '@/lib/supabase/server';
import { getWorkspaceContext } from '@/lib/workspace';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { FINANCE_PROPOSALS, FINANCE_PROPOSAL_VERSION } from '@/lib/finance-proposals';

type ProposalType = keyof typeof FINANCE_PROPOSALS;
const approverRoles = ['company_admin', 'finance_officer'];
const pagePath = '/accounting/configuration';

export async function submitFinanceConfigurationProposal(formData: FormData): Promise<void> {
  const type = String(formData.get('configuration_type') ?? '') as ProposalType;
  if (!Object.prototype.hasOwnProperty.call(FINANCE_PROPOSALS, type)) redirect(pagePath + '?error=Invalid%20finance%20proposal');
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) redirect(pagePath + '?error=Sign%20in%20to%20an%20active%20workspace');
  if (!approverRoles.includes(ctx.membership.role)) redirect(pagePath + '?error=Finance%20Officer%20or%20Company%20Admin%20access%20required');
  const supabase = await createClient();
  const { error } = await supabase.rpc('submit_finance_configuration_proposal', {
    p_organization_id: ctx.organization.id,
    p_configuration_type: type,
    p_version: FINANCE_PROPOSAL_VERSION,
    p_proposal: FINANCE_PROPOSALS[type]
  });
  if (error) redirect(pagePath + '?error=' + encodeURIComponent(error.message));
  revalidatePath(pagePath);
  redirect(pagePath + '?result=submitted');
}

export async function activateFinanceConfiguration(): Promise<void> {
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) redirect(pagePath + '?error=Sign%20in%20to%20an%20active%20workspace');
  if (!approverRoles.includes(ctx.membership.role)) redirect(pagePath + '?error=Finance%20Officer%20or%20Company%20Admin%20access%20required');
  const supabase = await createClient();
  const { error } = await supabase.rpc('activate_approved_finance_configuration', {
    p_organization_id: ctx.organization.id
  });
  if (error) redirect(pagePath + '?error=' + encodeURIComponent(error.message));
  revalidatePath(pagePath);
  revalidatePath('/accounting');
  redirect(pagePath + '?result=activated');
}

export async function decideFinanceConfiguration(formData: FormData): Promise<void> {
  const id = String(formData.get('signoff_id') ?? '');
  const decision = String(formData.get('decision') ?? '');
  const note = String(formData.get('decision_note') ?? '').trim();
  if (!id || !['approved', 'rejected'].includes(decision)) redirect(pagePath + '?error=Invalid%20approval%20decision');
  if (decision === 'rejected' && note.length < 5) redirect(pagePath + '?error=Rejection%20reason%20must%20be%20at%20least%205%20characters');
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) redirect(pagePath + '?error=Sign%20in%20to%20an%20active%20workspace');
  if (!approverRoles.includes(ctx.membership.role)) redirect(pagePath + '?error=Finance%20Officer%20or%20Company%20Admin%20access%20required');
  const supabase = await createClient();
  const { error } = await supabase.rpc('decide_finance_configuration', {
    p_signoff_id: id,
    p_decision: decision,
    p_note: note || null
  });
  if (error) redirect(pagePath + '?error=' + encodeURIComponent(error.message));
  revalidatePath(pagePath);
  redirect(pagePath + '?result=' + decision);
}
