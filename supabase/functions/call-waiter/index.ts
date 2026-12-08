import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...corsHeaders,'Content-Type':'application/json'}});
Deno.serve(async(req)=>{
 if(req.method==='OPTIONS') return new Response('ok',{headers:corsHeaders});
 if(req.method!=='POST') return reply({error:'Method not allowed'},405);
 try{
  const {slug,qr_token,table_number}=await req.json();
  if(!slug||(!String(qr_token||'').trim()&&!String(table_number||'').trim())) throw new Error('Restaurant and table are required.');
  const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const {data:r,error}=await db.from('restaurants').select('id').eq('slug',String(slug)).eq('status','active').single();
  if(error||!r) throw new Error('Restaurant not found.');
  let safeTable=String(table_number||'').trim().slice(0,20);
  if(qr_token){const {data:table,error:tableError}=await db.from('restaurant_tables').select('table_number').eq('restaurant_id',r.id).eq('qr_token',String(qr_token)).eq('is_active',true).single();if(tableError||!table)throw new Error('This table QR is unlinked or inactive.');safeTable=table.table_number;}else{const {data:table}=await db.from('restaurant_tables').select('id').eq('restaurant_id',r.id).eq('table_number',safeTable).eq('is_active',true).maybeSingle();if(!table)throw new Error('This table QR is unlinked or inactive.');}
  const recentCutoff=new Date(Date.now()-60_000).toISOString();
  const {data:recent}=await db.from('waiter_calls').select('id').eq('restaurant_id',r.id).eq('table_number',safeTable).eq('status','pending').gte('created_at',recentCutoff).maybeSingle();
  if(recent) return reply({ok:true,duplicate:true,call_id:recent.id});
  const {data,error:insertError}=await db.from('waiter_calls').insert({restaurant_id:r.id,table_number:safeTable}).select('id').single();
  if(insertError) throw insertError;
  return reply({ok:true,call_id:data.id});
 }catch(e){return reply({error:e instanceof Error?e.message:'Could not call the owner'},400);}
});
