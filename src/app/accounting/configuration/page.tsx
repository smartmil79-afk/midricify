import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { getWorkspaceContext } from "@/lib/workspace";
import { FINANCE_PROPOSALS, FINANCE_PROPOSAL_VERSION } from "@/lib/finance-proposals";
import { activateFinanceConfiguration, decideFinanceConfiguration, submitFinanceConfigurationProposal } from "@/app/actions/finance-configuration";

type Signoff = {
  id: string;
  configuration_type: keyof typeof FINANCE_PROPOSALS;
  version: string;
  status: "pending" | "approved" | "rejected";
  submitted_by: string;
  submitted_at: string;
  decided_by: string | null;
  decided_at: string | null;
  decision_note: string | null;
};

const viewRoles = ["company_admin", "finance_officer", "accountant", "auditor"];
const approverRoles = ["company_admin", "finance_officer"];
const labels: Record<string, string> = {
  chart_of_accounts: "Chart of Accounts",
  account_mappings: "Account mappings",
  opening_balance_policy: "Opening-balance policy"
};
const date = (value: string | null) => value ? new Date(value).toLocaleString("en-NG", { dateStyle: "medium", timeStyle: "short" }) : "—";

function canActivate(role: string) { return approverRoles.includes(role); }\n\nfunction Status({status}:{status:Signoff["status"]}) {
  const style = status === "approved" ? "bg-emerald-50 text-emerald-700" : status === "rejected" ? "bg-rose-50 text-rose-700" : "bg-amber-50 text-amber-800";
  return <span className={`rounded-full px-2.5 py-1 text-xs font-semibold ${style}`}>{status.toUpperCase()}</span>;
}

export default async function FinanceConfigurationPage({searchParams}:{searchParams:Promise<{result?:string;error?:string}>}) {
  const params = await searchParams;
  const ctx = await getWorkspaceContext();
  if (!ctx?.organization || !ctx.membership) return <main className="min-h-screen bg-slate-50 p-8"><section className="mx-auto max-w-5xl rounded-2xl border bg-white p-8"><h1 className="text-2xl font-bold">Finance Configuration & Sign-off</h1><p className="mt-2 text-slate-600">Sign in to an active workspace to review finance proposals.</p></section></main>;
  if (!viewRoles.includes(ctx.membership.role)) return <main className="min-h-screen bg-slate-50 p-8"><section className="mx-auto max-w-5xl rounded-2xl border bg-white p-8"><h1 className="text-2xl font-bold">Finance Configuration & Sign-off</h1><p className="mt-2 text-slate-600">This section is restricted to Company Admins, Finance Officers, Accountants and Auditors.</p><Link href="/accounting" className="mt-4 inline-block text-sm font-semibold text-blue-700">← Back to Accounting</Link></section></main>;

  const supabase = await createClient();
  const { data } = await supabase.from("finance_configuration_signoffs")
    .select("id,configuration_type,version,status,submitted_by,submitted_at,decided_by,decided_at,decision_note")
    .eq("organization_id", ctx.organization.id)
    .order("submitted_at", { ascending: false });
  const latest = new Map<string, Signoff>();
  for (const row of data ?? []) if (!latest.has(row.configuration_type)) latest.set(row.configuration_type, row as Signoff);
  const { data: activation } = await supabase.from("finance_configuration_activations")
    .select("version,activated_at,accounts_created,mappings_created")
    .eq("organization_id", ctx.organization.id)
    .maybeSingle();
  const allApproved = ["chart_of_accounts","account_mappings","opening_balance_policy"]
    .every((type) => latest.get(type)?.status === "approved");
  const actorIds = [...new Set((data ?? []).flatMap((row: any) => [row.submitted_by, row.decided_by].filter(Boolean)))];
  const { data: profiles } = actorIds.length ? await supabase.from("profiles").select("id,full_name").in("id", actorIds) : { data: [] };
  const actorNames = new Map((profiles ?? []).map((profile: any) => [profile.id, profile.full_name || profile.id]));
  const canApprove = approverRoles.includes(ctx.membership.role);

  return <main className="min-h-screen bg-slate-50 p-5 md:p-10"><div className="mx-auto max-w-7xl">
    <Link href="/accounting" className="text-sm font-medium text-blue-700">← Accounting</Link>
    <div className="mt-4 flex flex-wrap items-start justify-between gap-4"><div><h1 className="text-3xl font-bold text-slate-900">Finance Configuration & Sign-off</h1><p className="mt-2 text-slate-600">Review and formally approve the proposed accounting foundation for {ctx.organization.name}.</p></div><span className="rounded-xl border bg-white px-4 py-2 text-sm text-slate-600">Base currency: <strong className="text-slate-900">{ctx.organization.base_currency}</strong></span></div>
    {params.error && <div className="mt-5 rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-800">{params.error}</div>}
    {params.result && <div className="mt-5 rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-800">Finance configuration action recorded: {params.result.replaceAll("_"," ")}.</div>}
    <div className="mt-5 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-900"><strong>Important:</strong> These are proposed defaults, not approved accounting policy. Approval records the Finance decision only. It does not create accounts, post journals, migrate historical invoices or payments, or change production.</div>

    {activation ? (
      <section className="mt-6 rounded-2xl border border-emerald-200 bg-emerald-50 p-5 text-sm text-emerald-900">
        <strong>Configuration activated</strong>
        <p className="mt-1">Version {activation.version} activated on {date(activation.activated_at)}. {activation.accounts_created} new accounts and {activation.mappings_created} new mappings were installed. Opening-balance policy remains approved but no opening journal was posted.</p>
      </section>
    ) : allApproved && canActivate(ctx.membership.role) ? (
      <form action={activateFinanceConfiguration} className="mt-6 rounded-2xl border border-blue-200 bg-blue-50 p-5">
        <h2 className="font-semibold text-blue-950">All finance proposals are approved</h2>
        <p className="mt-1 text-sm text-blue-900">Install the approved Chart of Accounts and procurement/AP mappings for this workspace. This will not post opening balances or alter historical transactions.</p>
        <button className="mt-4 rounded-lg bg-blue-700 px-4 py-2.5 text-sm font-semibold text-white hover:bg-blue-800">Activate approved configuration</button>
      </form>
    ) : null}

    <div className="mt-7 grid gap-6 xl:grid-cols-2">
      <section className="rounded-2xl border bg-white p-5">
        <div className="flex items-center justify-between gap-3"><h2 className="text-lg font-semibold">1. Proposed Chart of Accounts</h2>{latest.has("chart_of_accounts") && <Status status={latest.get("chart_of_accounts")!.status}/>}</div>
        <p className="mt-2 text-sm leading-6 text-slate-600">{FINANCE_PROPOSALS.chart_of_accounts.summary}</p>
        <div className="mt-4 overflow-x-auto"><table className="w-full text-left text-sm"><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="py-2 pr-3">Code</th><th className="py-2 pr-3">Account</th><th className="py-2 pr-3">Type</th><th className="py-2">Normal</th></tr></thead><tbody>{FINANCE_PROPOSALS.chart_of_accounts.accounts.map(a=><tr key={a.code} className="border-b last:border-0"><td className="py-2 pr-3 font-mono">{a.code}</td><td className="py-2 pr-3">{a.name}{a.control && <span className="ml-2 text-xs text-slate-500">Control</span>}</td><td className="py-2 pr-3 capitalize">{a.type.replaceAll("_"," ")}</td><td className="py-2 capitalize">{a.normal}</td></tr>)}</tbody></table></div>
        <ProposalActions type="chart_of_accounts" signoff={latest.get("chart_of_accounts")} canApprove={canApprove} currentUserId={ctx.user.id} actorNames={actorNames}/>
      </section>

      <section className="rounded-2xl border bg-white p-5">
        <div className="flex items-center justify-between gap-3"><h2 className="text-lg font-semibold">2. Proposed Account Mappings</h2>{latest.has("account_mappings") && <Status status={latest.get("account_mappings")!.status}/>}</div>
        <p className="mt-2 text-sm leading-6 text-slate-600">{FINANCE_PROPOSALS.account_mappings.summary}</p>
        <div className="mt-4 overflow-x-auto"><table className="w-full text-left text-sm"><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="py-2 pr-3">System key</th><th className="py-2 pr-3">Suggested account</th><th className="py-2">Finance note</th></tr></thead><tbody>{FINANCE_PROPOSALS.account_mappings.mappings.map(m=><tr key={m.key} className="border-b last:border-0 align-top"><td className="py-2 pr-3 font-mono text-xs">{m.key}</td><td className="py-2 pr-3">{m.code} · {m.account}</td><td className="py-2 text-xs text-slate-600">{m.note}</td></tr>)}</tbody></table></div>
        <ProposalActions type="account_mappings" signoff={latest.get("account_mappings")} canApprove={canApprove} currentUserId={ctx.user.id} actorNames={actorNames}/>
      </section>

      <section className="rounded-2xl border bg-white p-5 xl:col-span-2">
        <div className="flex items-center justify-between gap-3"><h2 className="text-lg font-semibold">3. Opening-Balance & Historical AP Policy</h2>{latest.has("opening_balance_policy") && <Status status={latest.get("opening_balance_policy")!.status}/>}</div>
        <p className="mt-2 text-sm leading-6 text-slate-600">{FINANCE_PROPOSALS.opening_balance_policy.summary}</p>
        <div className="mt-4 grid gap-3 md:grid-cols-2">{FINANCE_PROPOSALS.opening_balance_policy.rules.map((r,i)=><div key={r.heading} className="rounded-xl border bg-slate-50 p-4"><h3 className="font-semibold text-slate-900">{i+1}. {r.heading}</h3><p className="mt-1 text-sm leading-6 text-slate-600">{r.detail}</p></div>)}</div>
        <ProposalActions type="opening_balance_policy" signoff={latest.get("opening_balance_policy")} canApprove={canApprove} currentUserId={ctx.user.id} actorNames={actorNames}/>
      </section>
    </div>
    <p className="mt-6 text-xs text-slate-500">Proposal version: {FINANCE_PROPOSAL_VERSION}. A rejection requires a reason. The submitter cannot approve their own proposal. Every decision is preserved in the versioned sign-off history and records the approver and timestamp.</p>
  </div></main>;
}

function ProposalActions({type,signoff,canApprove,currentUserId,actorNames}:{type:keyof typeof FINANCE_PROPOSALS;signoff?:Signoff;canApprove:boolean;currentUserId:string;actorNames:Map<string,string>}) {
  if (!signoff) {
    return canApprove ? <form action={submitFinanceConfigurationProposal} className="mt-5 border-t pt-4"><input type="hidden" name="configuration_type" value={type}/><button className="rounded-lg bg-blue-700 px-4 py-2.5 text-sm font-semibold text-white hover:bg-blue-800">Submit for Finance approval</button></form> : <p className="mt-5 border-t pt-4 text-sm text-slate-500">A Finance Officer or Company Admin must submit this proposal.</p>;
  }
  if (signoff.status === "approved") return <div className="mt-5 rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-900"><strong>Approved</strong><p className="mt-1">Submitted by {actorNames.get(signoff.submitted_by) || signoff.submitted_by}. Approved by {actorNames.get(signoff.decided_by || "") || signoff.decided_by} on {date(signoff.decided_at)}. {signoff.decision_note || "No additional comment."}</p></div>;
  if (signoff.status === "rejected") return <div className="mt-5 rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-900"><strong>Rejected</strong><p className="mt-1">Submitted by {actorNames.get(signoff.submitted_by) || signoff.submitted_by}. Decision by {actorNames.get(signoff.decided_by || "") || signoff.decided_by} on {date(signoff.decided_at)}.</p><p className="mt-2">{signoff.decision_note || "No rejection reason was supplied."}</p><p className="mt-2 text-xs">The proposal must be revised and assigned a new version before it can be resubmitted.</p></div>;
  const isSubmitter = signoff.submitted_by === currentUserId;
  return <div className="mt-5 border-t pt-4"><p className="text-sm font-medium text-amber-800">Awaiting an independent Finance decision · submitted by {actorNames.get(signoff.submitted_by) || signoff.submitted_by} on {date(signoff.submitted_at)}</p>{canApprove && !isSubmitter && <form action={decideFinanceConfiguration} className="mt-3 grid gap-3"><input type="hidden" name="signoff_id" value={signoff.id}/><textarea name="decision_note" rows={2} placeholder="Approval note or rejection reason" className="w-full rounded-lg border p-3 text-sm" required/><div className="flex flex-wrap gap-2"><button name="decision" value="approved" className="rounded-lg bg-emerald-700 px-4 py-2 text-sm font-semibold text-white">Approve</button><button name="decision" value="rejected" className="rounded-lg border border-rose-300 bg-white px-4 py-2 text-sm font-semibold text-rose-700">Reject</button></div></form>}{isSubmitter && <p className="mt-3 text-sm text-slate-500">You submitted this proposal. Another authorised Finance Officer or Company Admin must decide it.</p>}</div>;
}
