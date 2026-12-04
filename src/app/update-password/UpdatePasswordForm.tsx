'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { createClient } from '@/lib/supabase/client';

export default function UpdatePasswordForm() {
  const [ready, setReady] = useState(false);
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const supabase = createClient();
    let active = true;
    const { data: listener } = supabase.auth.onAuthStateChange((event, session) => {
      if (active && (event === 'PASSWORD_RECOVERY' || session)) setReady(true);
    });
    supabase.auth.getSession().then(({ data }) => {
      if (active && data.session) setReady(true);
    });
    return () => { active = false; listener.subscription.unsubscribe(); };
  }, []);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault(); setError(''); setMessage('');
    if (password.length < 12) { setError('Use at least 12 characters for your new password.'); return; }
    if (password !== confirm) { setError('The passwords do not match.'); return; }
    setBusy(true);
    try {
      const supabase = createClient();
      const { error } = await supabase.auth.updateUser({ password });
      if (error) throw error;
      setPassword(''); setConfirm('');
      setMessage('Your password has been updated. You can now sign in with your new password.');
      await supabase.auth.signOut();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to update password. Request a new reset link and try again.');
    } finally { setBusy(false); }
  }

  return <div className="mt-6">
    {!ready ? <p className="text-sm text-slate-600">Open this page using the password-reset link sent to your email. If the link has expired, request another one.</p> : <form onSubmit={submit} className="space-y-4">
      <label className="block text-sm font-medium">New password
        <input type="password" required minLength={12} autoComplete="new-password" value={password} onChange={e => setPassword(e.target.value)} className="mt-1 w-full border border-slate-300 rounded-lg px-3 py-2.5 outline-none focus:ring-2 focus:ring-blue-500" />
      </label>
      <label className="block text-sm font-medium">Confirm new password
        <input type="password" required minLength={12} autoComplete="new-password" value={confirm} onChange={e => setConfirm(e.target.value)} className="mt-1 w-full border border-slate-300 rounded-lg px-3 py-2.5 outline-none focus:ring-2 focus:ring-blue-500" />
      </label>
      {error && <p role="alert" className="text-sm text-red-600 bg-red-50 rounded-lg p-3">{error}</p>}
      {message && <p role="status" className="text-sm text-emerald-700 bg-emerald-50 rounded-lg p-3">{message}</p>}
      <button disabled={busy} className="w-full bg-blue-600 disabled:opacity-60 text-white rounded-lg py-2.5 font-semibold">{busy ? 'Updating…' : 'Update password'}</button>
    </form>}
    <p className="text-sm text-center mt-5"><Link href="/login" className="text-blue-600 font-medium">Back to sign in</Link></p>
  </div>;
}
