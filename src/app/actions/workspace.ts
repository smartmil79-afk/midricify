'use server';
import { createClient } from '@/lib/supabase/server';
import { getWorkspaceContext } from '@/lib/workspace';
import { revalidatePath } from 'next/cache';

export async function createDepartment(formData: FormData) {
  const name = String(formData.get('name') ?? '').trim();
  const code = String(formData.get('code') ?? '').trim().toUpperCase();
  if (name.length < 2) return { error: 'Department name must be at least 2 characters.' };
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) return { error: 'Please sign in to an active workspace first.' };
  if (ctx.membership.role !== 'company_admin') return { error: 'Only Company Admins can manage departments.' };
  const supabase = await createClient();
  const { error } = await supabase.from('departments').insert({ organization_id: ctx.organization.id, name, code: code || null });
  if (error) return { error: error.message };
  revalidatePath('/settings/departments'); revalidatePath('/'); return { success: true };
}

export async function createInvitation(formData: FormData) {
  const email = String(formData.get('email') ?? '').trim().toLowerCase();
  const role = String(formData.get('role') ?? 'requester');
  if (!email || !email.includes('@')) return { error: 'Enter a valid email address.' };
  const allowed = ['requester','department_head','procurement_officer','auditor','finance_officer','accountant','storekeeper','executive_approver'];
  if (!allowed.includes(role)) return { error: 'Invalid role selected.' };
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) return { error: 'Please sign in to an active workspace first.' };
  if (ctx.membership.role !== 'company_admin') return { error: 'Only Company Admins can invite users.' };
  const supabase = await createClient();
  const { error } = await supabase.from('organization_invitations').upsert({ organization_id: ctx.organization.id, email, role, invited_by: ctx.user.id, status: 'pending' }, { onConflict: 'organization_id,email' });
  if (error) return { error: error.message };
  revalidatePath('/settings/team'); return { success: true, message: 'Invitation record created. Email delivery is not configured yet.' };
}
