'use client';

import { useState } from 'react';
import Link from 'next/link';
import { createClient } from '@/lib/supabase/client';

export default function ForgotPasswordForm() {
  const [email, setEmail] = useState('');
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true); setMessage(''); setError('');
    try {
      const supabase = createClient();
      const redirectTo = `${window.location.origin}/update-password`;
      const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo });
      if (error) throw error;
      setMessage('If an account exists for that email, a password reset link has been sent. Check your inbox and spam folder.');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to request a password reset. Please try again.');
    } finally { setBusy(false); }
  }

  return <form onSubmit={submit} className="space-y-4 mt-6">
    <label className="block text-sm font-medium">Email address
      <input type="email" required autoComplete="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="you@company.com" className="mt-1 w-full border border-slate-300 rounded-lg px-3 py-2.5 outline-none focus:ring-2 focus:ring-blue-500" />
    </label>
    {error && <p role="alert" className="text-sm text-red-600 bg-red-50 rounded-lg p-3">{error}</p>}
    {message && <p role="status" className="text-sm text-emerald-700 bg-emerald-50 rounded-lg p-3">{message}</p>}
    <button disabled={busy} className="w-full bg-blue-600 disabled:opacity-60 text-white rounded-lg py-2.5 font-semibold">{busy ? 'Sending…' : 'Send reset link'}</button>
    <p className="text-sm text-center"><Link href="/login" className="text-blue-600 font-medium">Back to sign in</Link></p>
  </form>;
}
