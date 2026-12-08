import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...corsHeaders,'Content-Type':'application/json'}});
Deno.serve(async(req)=>{
 if(req.method==='OPTIONS') return new Response('ok',{headers:corsHeaders});
 if(req.method!=='POST') return reply({error:'Method not allowed'},405);
 let createdUserId:string|null=null;
 const admin=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{autoRefreshToken:false,persistSession:false}});
 try{
  const body=await req.json();
  const full_name=String(body.full_name||'').trim(), restaurant_name=String(body.restaurant_name||'').trim();
  const email=String(body.email||'').trim().toLowerCase(), password=String(body.password||'');
  if(!full_name||!restaurant_name||!email||password.length<10) return reply({error:'Enter owner name, restaurant name, valid email and a password of at least 10 characters.'},400);
  const {data:userData,error:userError}=await admin.auth.admin.createUser({email,password,email_confirm:true,user_metadata:{full_name}});
  if(userError||!userData.user) throw userError||new Error('Could not create authentication account.');
  createdUserId=userData.user.id;
  const base=restaurant_name.toLowerCase().normalize('NFKD').replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'').slice(0,48)||'restaurant';
  const slug=`${base}-${crypto.randomUUID().slice(0,7)}`;
  const {data:workspace,error:workspaceError}=await admin.rpc('create_owner_workspace',{p_user_id:createdUserId,p_full_name:full_name,p_restaurant_name:restaurant_name,p_phone:String(body.phone||''),p_address:String(body.address||''),p_slug:slug});
  if(workspaceError) throw workspaceError;
  return reply({ok:true,restaurant_id:workspace.restaurant_id,slug});
 }catch(e){
  if(createdUserId){const {data:profile}=await admin.from('profiles').select('restaurant_id').eq('id',createdUserId).maybeSingle();if(profile?.restaurant_id){const {error:restaurantCleanupError}=await admin.from('restaurants').delete().eq('id',profile.restaurant_id);if(restaurantCleanupError)console.error('Restaurant rollback cleanup failed:',restaurantCleanupError.message);}let cleanupError:any=null;for(let attempt=0;attempt<2;attempt++){const result=await admin.auth.admin.deleteUser(createdUserId);cleanupError=result.error;if(!cleanupError)break;}if(cleanupError)console.error('Signup rollback cleanup failed:',cleanupError.message);}
  return reply({error:e instanceof Error?e.message:'Unable to create owner workspace.'},400);
 }
});
