// Mount actual voting and administrator components with real AuthProvider and commerce hook.
import React,{useState} from 'react';
import {createRoot} from 'react-dom/client';
import '../../src/i18n';
import {AuthProvider,useAuth} from '../../src/auth/AuthContext';
import {supabase} from '../../src/lib/supabase';
import TennisVotePreview from '../../src/components/layout/TennisVotePreview';
import TennisVoteAdminPanel from '../../src/components/admin/TennisVoteAdminPanel';
function Screen(){
 const {user,authLoading}=useAuth();
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[error,setError]=useState('');
 if(authLoading)return <p>Loading</p>;
 if(!user)return <form onSubmit={async e=>{e.preventDefault();const r=await supabase.auth.signInWithPassword({email,password});setError(r.error?'Login failed':'')}}>
 <label>Email<input value={email} onChange={e=>setEmail(e.target.value)}/></label>
 <label>Password<input type="password" value={password} onChange={e=>setPassword(e.target.value)}/></label><button>Sign in</button><p>{error}</p></form>;
 return <><output data-testid="account">{user.id}</output><TennisVotePreview key={user.id} accountId={user.id} guest={!!user.is_anonymous}/><TennisVoteAdminPanel/></>;
}
createRoot(document.getElementById('root')!).render(<AuthProvider><Screen/></AuthProvider>);
