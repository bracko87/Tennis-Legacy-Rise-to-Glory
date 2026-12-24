import { useEffect, useState, type ReactNode } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useAuth } from '../../auth/AuthContext'
import { supabase } from '../../lib/supabase'
import GameLayout from '../../components/layout/GameLayout'
import '../../styles/community-support.css'
import '../../styles/forum.css'

type Category = {id:string;title:string;description:string;admin_only:boolean}
type Post = {id:string;author_id:string;author_name:string;body:string;created_at:string}
type Thread = Post & {category_id:string;title:string;pinned:boolean;locked:boolean;updated_at:string}
type Report = {id:string;thread_id:string;reply_id:string|null;reason:string;created_at:string}
const size=20
function ForumLayout({children}:{children:ReactNode}){
 const {player,user,authLoading}=useAuth()
 if(authLoading)return <p role="status">Loading session…</p>
 if(player && user)return <GameLayout title="Forum" subtitle="Tennis Legacy community">{children}</GameLayout>
 return <main className="tl-forum-public"><nav className="tl-forum-actions"><Link to="/">Tennis Legacy</Link> · <Link to="/login">Sign in</Link> · <Link to="/register">Register</Link></nav>{children}</main>
}
export default function ForumPage(){
 const {user,player,isAdmin}=useAuth()
 const canPost=Boolean(user && !user.is_anonymous && (player || isAdmin))
 const [params,setParams]=useSearchParams()
 const category=params.get('category') || ''
 const threadId=params.get('thread') || ''
 const [categories,setCategories]=useState<Category[]>([])
 const [threads,setThreads]=useState<Thread[]>([])
 const [thread,setThread]=useState<Thread|null>(null)
 const [replies,setReplies]=useState<Post[]>([])
 const [reports,setReports]=useState<Report[]>([])
 const [page,setPage]=useState(0)
 const [total,setTotal]=useState(0)
 const [search,setSearch]=useState('')
 const [title,setTitle]=useState('')
 const [body,setBody]=useState('')
 const [creating,setCreating]=useState(false)
 const [busy,setBusy]=useState(false)
 const [loading,setLoading]=useState(true)
 const [error,setError]=useState('')
 const [revision,setRevision]=useState(0)
 const [showReports,setShowReports]=useState(false)
 useEffect(()=>{setPage(0);setCreating(false);setBody('');setTitle('')},[category,threadId])
 useEffect(()=>{
 let alive=true
 setLoading(true);setError('');setThread(null)
 async function load(){
 try{
 const c=await supabase.from('tl_forum_categories').select('*').order('sort_order')
 if(c.error)throw c.error
 if(!alive)return
 setCategories(c.data || [])
 if(threadId){
 const t=await supabase.from('tl_forum_threads').select('*').eq('id',threadId).single()
 if(t.error)throw t.error
 const p=await supabase.from('tl_forum_replies').select('*',{count:'exact'}).eq('thread_id',threadId).order('created_at').order('id').range(page*size,(page+1)*size-1)
 if(p.error)throw p.error
 if(alive){setThread(t.data);setReplies(p.data || []);setTotal(p.count || 0)}
 }else{
 let q=supabase.from('tl_forum_threads').select('*',{count:'exact'}).order('pinned',{ascending:false}).order('updated_at',{ascending:false}).order('id')
 if(category)q=q.eq('category_id',category)
 if(search.trim())q=q.ilike('title','%'+search.trim()+'%')
 const t=await q.range(page*size,(page+1)*size-1)
 if(t.error)throw t.error
 if(alive){setThreads(t.data || []);setTotal(t.count || 0)}
 }
 if(isAdmin && showReports){
 const r=await supabase.from('tl_forum_reports').select('*').order('created_at',{ascending:false}).limit(100)
 if(r.error)throw r.error
 if(alive)setReports(r.data || [])
 }
 }catch(e){if(alive)setError((e as Error).message || 'Unable to load forum')}
 finally{if(alive)setLoading(false)}
 }
 void load();return()=>{alive=false}
 },[category,threadId,page,search,revision,isAdmin,showReports])
 async function write(action:string,replyId:string|null=null,content:string|null=null){
 if(!canPost || busy)return
 setBusy(true);setError('')
 try{
 const {data,error}=await supabase.rpc('tl_forum_write_v1',{p_action:action,p_id:threadId || null,p_category:category || null,p_title:title || null,p_body:content ?? body,p_reply_id:replyId})
 if(error)throw error
 if(action==='create')setParams({category,thread:data})
 else if(action==='delete' && !replyId)setParams({category:thread?.category_id || category})
 setBody('');setTitle('');setCreating(false);setRevision(v=>v+1);if(action==='report')window.alert('Report submitted')
 }catch(e){setError((e as Error).message || 'Unable to save')}
 finally{setBusy(false)}
 }
 async function adminAction(action:string,args:Record<string,string>){
 if(!isAdmin || busy)return
 setBusy(true);setError('')
 try{
 const result=await supabase.rpc('tl_forum_write_v1',{p_action:action,...args})
 if(result.error)throw result.error
 setRevision(v=>v+1)
 }catch(e){setError((e as Error).message)}finally{setBusy(false)}
 }
 function saveCategory(c?:Category){
 const id=c?.id || window.prompt('Category ID (lowercase letters, numbers, hyphens)')
 if(!id)return
 const name=window.prompt('Category title',c?.title || '')
 if(!name)return
 const description=window.prompt('Category description',c?.description || '')
 if(!description)return
 void adminAction('category_save',{p_category:id,p_title:name,p_body:description})
 }
 const current=categories.find(c=>c.id===category)
 function postActions(p:Post,replyId:string|null){
 return canPost && <div className="tl-forum-actions">
 {(isAdmin || (p.author_id===user?.id && !thread?.locked)) && <button disabled={busy} onClick={()=>{const v=window.prompt('Edit post',p.body);if(v?.trim())void write('edit',replyId,v)}}>Edit</button>}
 <button disabled={busy} onClick={()=>{const v=window.prompt('Reason for reporting');if(v?.trim())void write('report',replyId,v)}}>Report</button>
 {isAdmin && <button disabled={busy} onClick={()=>{if(window.confirm('Permanently delete this post?'))void write('delete',replyId)}}>Delete</button>}
 </div>
 }
 return <GameLayout title="Forum" subtitle="Tennis Legacy community">
 <div className="tlg-community-page tl-forum">
 <section className="tlg-community-panel">
 <header><span>Community</span><h2>Forum</h2><p>Discuss Tennis Legacy with other players.</p></header>
 <nav className="tl-forum-actions"><Link to="/game/forum">All categories</Link>{current && <Link to={'/game/forum?category='+current.id}>{current.title}</Link>}{isAdmin && <><button onClick={()=>setShowReports(v=>!v)}>Moderation reports</button><button disabled={busy} onClick={()=>saveCategory()}>Add category</button>{current && <button disabled={busy} onClick={()=>saveCategory(current)}>Edit category</button>}</>}</nav>
 {!canPost && <p>Register a permanent player account to create topics and reply. <Link to={user?.is_anonymous ? "/guest/register" : "/register"}>Register</Link></p>}
 {error && <p role="alert">{error}</p>}
 {isAdmin && showReports && <section><h3>Reports (latest 100)</h3>{reports.map(r=><p key={r.id}><Link to={'/game/forum?thread='+r.thread_id}>View thread</Link> · {r.reason} {r.reply_id && ' · Reply report'} <button disabled={busy} onClick={()=>adminAction('report_resolve',{p_id:r.id})}>Resolve</button></p>)}{!reports.length && <p>No reports.</p>}</section>}
 {!threadId && !category && <div className="tl-forum-categories">{categories.map(c=><Link className="tlg-community-info-card" key={c.id} to={'/game/forum?category='+c.id}><strong>{c.title}</strong><p>{c.description}</p></Link>)}</div>}
 {!threadId && <><div className="tl-forum-actions"><h3>{current?.title || 'Latest discussions'}</h3>{canPost && current && (!current.admin_only || isAdmin) && <button onClick={()=>setCreating(v=>!v)}>New topic</button>}</div>
 <input aria-label="Search topics" placeholder="Search topics" value={search} onChange={e=>{setSearch(e.target.value);setPage(0)}}/>
 {creating && <form onSubmit={e=>{e.preventDefault();void write('create')}}><input required minLength={3} maxLength={160} placeholder="Topic title" value={title} onChange={e=>setTitle(e.target.value)}/><textarea required maxLength={10000} placeholder="Your message" value={body} onChange={e=>setBody(e.target.value)}/><button disabled={busy}>Publish topic</button></form>}
 {!loading && !threads.length && <p>No discussions yet.</p>}
 {threads.map(t=><article className="tl-forum-post" key={t.id}><Link to={'/game/forum?category='+t.category_id+'&thread='+t.id}><strong>{t.pinned?'Pinned · ':''}{t.locked?'Locked · ':''}{t.title}</strong></Link><small>{t.author_name} · {new Date(t.updated_at).toLocaleString()}</small></article>)}</>}
 {threadId && thread && <><h2>{thread.title}</h2>{isAdmin && <div className="tl-forum-actions"><button disabled={busy} onClick={()=>void write('pin')}>{thread.pinned?'Unpin':'Pin'}</button><button disabled={busy} onClick={()=>void write('lock')}>{thread.locked?'Unlock':'Lock'}</button></div>}
 <article className="tl-forum-post"><strong>{thread.author_name}</strong><small>{new Date(thread.created_at).toLocaleString()}</small><p>{thread.body}</p>{postActions(thread,null)}</article>
 {replies.map(p=><article className="tl-forum-post" key={p.id}><strong>{p.author_name}</strong><small>{new Date(p.created_at).toLocaleString()}</small><p>{p.body}</p>{postActions(p,p.id)}</article>)}
 {canPost && (!thread.locked || isAdmin) && <form onSubmit={e=>{e.preventDefault();void write('reply')}}><textarea required maxLength={10000} placeholder="Write a reply" value={body} onChange={e=>setBody(e.target.value)}/><button disabled={busy}>Post reply</button></form>}
 {thread.locked && <p>This thread is locked.</p>}</>}
 {loading && <p role="status">Loading forum…</p>}
 {total>size && <div className="tl-forum-actions"><button disabled={page===0 || loading} onClick={()=>setPage(v=>v-1)}>Previous</button><span>Page {page+1} of {Math.ceil(total/size)}</span><button disabled={(page+1)*size>=total || loading} onClick={()=>setPage(v=>v+1)}>Next</button></div>}
 </section></div></ForumLayout>
}
