import Link from 'next/link';
import { getWorkspaceContext } from '@/lib/workspace';
import { createClient } from '@/lib/supabase/server';
import TeamManager from './TeamManager';

const roleLabel = (role: string) => role.replaceAll('_', ' ').replace(/\b\w/g, (c) => c.toUpperCase());

export default async function TeamPage() {
  const ctx = await getWorkspaceContext();
  const isAdmin = ctx?.membership?.role === 'company_admin';
  const supabase = await createClient();
  const organizationId = ctx?.organization?.id;

  const [{ data: memberships }, { data: invitations }] = organizationId
    ? await Promise.all([
        supabase.from('organization_memberships')
          .select('id,user_id,role,status,department_id,created_at')
          .eq('organization_id', organizationId)
          .eq('status', 'active')
          .order('created_at', { ascending: true }),
        isAdmin
          ? supabase.from('organization_invitations')
              .select('id,email,role,status,expires_at,created_at')
              .eq('organization_id', organizationId)
              .order('created_at', { ascending: false })
          : Promise.resolve({ data: [] as { id: string; email: string; role: string; status: string; expires_at: string | null; created_at: string }[] })
      ])
    : [{ data: [] }, { data: [] }];

  const userIds = (memberships ?? []).map((member) => member.user_id);
  const { data: profiles } = userIds.length
    ? await supabase.from('profiles').select('id,full_name').in('id', userIds)
    : { data: [] };
  const profileById = new Map((profiles ?? []).map((profile) => [profile.id, profile.full_name]));

  return (
    <main className="min-h-screen bg-slate-50 p-5 md:p-10">
      <div className="max-w-4xl mx-auto">
        <Link href="/settings" className="text-sm text-blue-700">← Settings</Link>
        <h1 className="text-2xl font-bold mt-4">Team & invitations</h1>
        <p className="text-slate-500 mt-1">Manage workspace membership.</p>

        {isAdmin && (
          <section className="bg-white border rounded-2xl p-5 mt-6">
            <h2 className="font-semibold">Invite a teammate</h2>
            <TeamManager />
            <p className="text-xs text-slate-500 mt-2">Invitation records are saved to this workspace. Email delivery and acceptance links are not configured yet.</p>
          </section>
        )}

        <section className="bg-white border rounded-2xl p-5 mt-4">
          <div className="flex items-center justify-between gap-3">
            <h2 className="font-semibold">Members <span className="text-slate-400 font-normal">({memberships?.length ?? 0})</span></h2>
            <span className="text-xs text-slate-500">{ctx?.organization?.name ?? 'No connected workspace'}</span>
          </div>
          <div className="mt-4 overflow-x-auto">
            <table className="w-full text-sm text-left">
              <thead className="text-xs uppercase text-slate-500 border-b"><tr><th className="py-3 pr-3">Member</th><th className="py-3 pr-3">Role</th><th className="py-3 pr-3">Department</th><th className="py-3">Status</th></tr></thead>
              <tbody className="divide-y">
                {(memberships ?? []).map((member) => (
                  <tr key={member.id}>
                    <td className="py-3 pr-3 font-medium">{profileById.get(member.user_id) || 'Workspace member'}<span className="block text-xs text-slate-400">{member.user_id}</span></td>
                    <td className="py-3 pr-3">{roleLabel(member.role)}</td>
                    <td className="py-3 pr-3">{member.department_id ? 'Assigned' : '—'}</td>
                    <td className="py-3"><span className="rounded-full bg-emerald-50 text-emerald-700 px-2 py-1 text-xs">{roleLabel(member.status)}</span></td>
                  </tr>
                ))}
                {!memberships?.length && <tr><td colSpan={4} className="py-6 text-center text-slate-500">No active members found for this workspace.</td></tr>}
              </tbody>
            </table>
          </div>
        </section>

        {isAdmin && (
          <section className="bg-white border rounded-2xl p-5 mt-4">
            <h2 className="font-semibold">Invitations <span className="text-slate-400 font-normal">({invitations?.length ?? 0})</span></h2>
            <div className="mt-4 overflow-x-auto">
              <table className="w-full text-sm text-left">
                <thead className="text-xs uppercase text-slate-500 border-b"><tr><th className="py-3 pr-3">Email</th><th className="py-3 pr-3">Role</th><th className="py-3 pr-3">Status</th><th className="py-3">Expires</th></tr></thead>
                <tbody className="divide-y">
                  {(invitations ?? []).map((invite) => (
                    <tr key={invite.id}>
                      <td className="py-3 pr-3 font-medium">{invite.email}</td>
                      <td className="py-3 pr-3">{roleLabel(invite.role)}</td>
                      <td className="py-3 pr-3">{roleLabel(invite.status)}</td>
                      <td className="py-3">{invite.expires_at ? new Date(invite.expires_at).toLocaleDateString() : '—'}</td>
                    </tr>
                  ))}
                  {!invitations?.length && <tr><td colSpan={4} className="py-6 text-center text-slate-500">No invitations for this workspace.</td></tr>}
                </tbody>
              </table>
            </div>
          </section>
        )}
      </div>
    </main>
  );
}
