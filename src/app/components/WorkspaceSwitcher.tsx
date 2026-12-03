import { createClient } from "@/lib/supabase/server";
import { getWorkspaceContext } from "@/lib/workspace";
import { switchWorkspace } from "@/app/actions/workspace-switch";

export async function WorkspaceSwitcher() {
  const ctx = await getWorkspaceContext();
  if (!ctx?.user) return null;
  const supabase = await createClient();
  const { data: memberships } = await supabase.from("organization_memberships")
    .select("organization_id")
    .eq("user_id", ctx.user.id)
    .eq("status", "active");
  const ids = [...new Set((memberships ?? []).map((m) => m.organization_id))];
  if (ids.length < 2) return null;
  const { data: organizations } = await supabase.from("organizations")
    .select("id,name,base_currency")
    .in("id", ids)
    .order("name");
  return <form action={switchWorkspace} className="fixed left-3 top-2 z-[59] md:left-[280px] md:top-4">
    <label htmlFor="active-workspace" className="sr-only">Active workspace</label>
    <select id="active-workspace" name="organization_id" defaultValue={ctx.organization?.id ?? ""}
      onChange={undefined}
      className="max-w-[46vw] rounded-full border border-slate-200 bg-white/95 px-3 py-2 text-xs font-semibold text-slate-800 shadow-md sm:max-w-64 sm:text-sm"
      aria-label="Switch workspace">
      {(organizations ?? []).map((org) => <option key={org.id} value={org.id}>{org.name} · {org.base_currency}</option>)}
    </select>
    <button type="submit" className="ml-1 rounded-full bg-slate-900 px-3 py-2 text-xs font-semibold text-white shadow-md">Switch</button>
  </form>;
}
