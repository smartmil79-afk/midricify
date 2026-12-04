'use server';

import { createClient } from '@/lib/supabase/server';
import { ACTIVE_WORKSPACE_COOKIE } from '@/lib/workspace';
import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';

export async function switchWorkspace(formData: FormData): Promise<void> {
  const organizationId = String(formData.get('organization_id') ?? '').trim();
  if (!organizationId) redirect('/');
  const supabase = await createClient();
  const { data: auth } = await supabase.auth.getUser();
  if (!auth.user) redirect('/login');

  const { data: membership, error } = await supabase
    .from('organization_memberships')
    .select('organization_id')
    .eq('user_id', auth.user.id)
    .eq('organization_id', organizationId)
    .eq('status', 'active')
    .maybeSingle();
  if (error || !membership) redirect('/?workspace_error=unauthorized');

  const cookieStore = await cookies();
  cookieStore.set(ACTIVE_WORKSPACE_COOKIE, membership.organization_id, {
    httpOnly: true,
    secure: process.env.NODE_ENV === 'production',
    sameSite: 'lax',
    path: '/',
    maxAge: 60 * 60 * 24 * 30
  });
  revalidatePath('/', 'layout');
  redirect('/');
}
